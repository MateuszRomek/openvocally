import Dictation
import DictationCore
import Foundation
import Hotkeys
import Observation
import Overlay
import OverlayCore
import Paste
import Storage
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "app")

/// Everything screen capture adds to the app: the switch, the capture store and its folder, the
/// Capture key and its overlay. The key is armed by the hotkey matcher only during a toggle
/// dictation with the switch on; `CapturePicker` says what each press does and `LiveCaptures` what
/// the pill hears of it.
@MainActor @Observable final class CaptureFeature {
  let screenCapture = ScreenCapture()
  /// The one captures folder, injected into the views that show captures. nil without a store.
  private(set) var folder: URL?
  @ObservationIgnored let overlay = CaptureOverlay()
  @ObservationIgnored private var tasks: [Task<Void, Never>] = []
  @ObservationIgnored private var hotkeys: Hotkeys?
  @ObservationIgnored private var live: LiveCaptures?

  /// Captures need the database: without history there is nowhere to keep them, so the
  /// pipeline gets no capture store.
  func services(_ services: DictationServices, database: AppDatabase?, paster: Paster?) async
    -> DictationServices
  {
    guard let database else { return services }
    var services = services
    let store = await Self.install(into: &services, database: database, paster: paster)
    folder = store.folder
    tasks.append(Task.detached { await store.watchTrash() })
    return services
  }

  /// The one wiring of the capture store into the pipeline, shared with the dictation harness.
  /// Captures whose files are gone are pasted without, as `SavedAttachments` decides.
  static func install(
    into services: inout DictationServices, database: AppDatabase, paster: Paster?,
    onPasted: @escaping @Sendable (Transcript, [DictationCore.ScreenCapture], PasteOutcome) -> Void = {
      _, _, _ in
    }
  ) async -> CaptureStore {
    let store = CaptureStore(root: AppData.directory, database: database)
    await store.prepare()
    services.screenCaptures = store.sink
    guard let paster else { return store }
    let folder = store.folder
    services.pasteCaptures = { transcript, captures, kind in
      let saved = SavedAttachments(captures, in: folder)
      if saved.missing > 0 {
        logger.notice("\(saved.missing, privacy: .public) capture files are gone; pasting without them")
      }
      let outcome = await paster.paste(saved.attachments, then: transcript, kind: kind)
      onPasted(transcript, captures, outcome)
      return outcome
    }
    return store
  }

  /// Starts listening to the Capture key and the session's captures, and shows them on `pill`.
  func attach(hotkeys: Hotkeys, pipeline: DictationPipeline, pill: NotchHost?) {
    self.hotkeys = hotkeys
    let live = Self.live(overlay: overlay, pill: pill, pipeline: pipeline)
    self.live = live
    setEnabled(screenCapture.enabled)
    screenCapture.onEnabledChange = { [weak self] on in self?.setEnabled(on) }
    overlay.onShownChange = { [weak hotkeys] up in
      hotkeys?.setCaptureOverlayUp(up)
      if up { CaptureSource.prefetch() }
    }
    tasks.append(
      Task {
        for await (key, pressedAt) in hotkeys.captureKeys {
          live.handle(key, at: pressedAt, keyLabel: hotkeys.bindings.trigger(for: .capture)?.label)
        }
      })
    let folder = folder
    tasks.append(
      Task { for await captures in pipeline.sessionCaptures { live.saved(captures, in: folder) } })
  }

  func stop() {
    for task in tasks { task.cancel() }
    tasks = []
  }

  /// The one owner of the switch: the matcher arms on the tap thread, the gate on the main actor.
  private func setEnabled(_ on: Bool) {
    hotkeys?.setCaptureEnabled(on)
    live?.setEnabled(on)
  }

  func didUpdate(_ update: DictationUpdate) {
    live?.follow(update.phase, of: update.session)
  }

  /// The one wiring of the overlay and the pill to a pipeline, shared with the dictation harness.
  static func live(overlay: CaptureOverlay, pill: NotchHost?, pipeline: DictationPipeline) -> LiveCaptures {
    LiveCaptures(
      overlay: overlay, pill: pill,
      taker: .init(
        shoot: { shoot($0, into: pipeline, session: $1) },
        record: { record($0, into: pipeline, session: $1, onStart: $2, onEnd: $3) },
        remove: { pipeline.removeCapture($0, from: $1) }))
  }

  /// A Screenshot-mode pick: the still is taken and saved to the session. Video picks belong to the recorder.
  private static func shoot(
    _ selection: CaptureSelection, into pipeline: DictationPipeline, session: SessionID
  ) {
    pipeline.addScreenshot(
      to: session, selectedAt: .now(), source: selection.source,
      take: { _ in
        let image = try await Screenshotter.take(selection)
        return try await Screenshotter.png(image)
      })
  }

  /// A Video-mode pick: records into the session until `stop()` on the returned recorder or
  /// the cap. The paste waits for the sealed file.
  private static func record(
    _ selection: CaptureSelection, into pipeline: DictationPipeline, session: SessionID,
    onStart: @escaping @Sendable (Date) -> Void, onEnd: @escaping @Sendable () -> Void
  ) -> VideoRecorder {
    let selectedAt = HostTime.now()
    var cap = VideoRecorder.cap
    #if DEBUG
      let seconds = UserDefaults.standard.double(forKey: "captureVideoCap")
      if seconds > 0 { cap = .seconds(seconds) }
    #endif
    let end = CaptureVideoEnd(onEnd)
    let recorder = VideoRecorder(selection, cap: cap, onStart: onStart, onEnd: { end() })
    let task = pipeline.addVideo(
      to: session, source: selection.source,
      record: { url in try await recorder.record(to: url, selectedAt: selectedAt) })
    Task {
      let saved = await task.value != nil
      end.saveFinished(saved: saved)
      guard saved, let stoppedAt = recorder.stoppedAt else { return }
      VideoRecorder.sealed(since: stoppedAt)
    }
    return recorder
  }
}
