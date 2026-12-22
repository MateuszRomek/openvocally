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
/// Capture key, its overlay and the capture pill. The key is armed by the hotkey matcher only
/// during a toggle dictation with the switch on; `CapturePicker` says what each press does. The
/// overlay and the pill go away as soon as that dictation leaves recording, whether it stopped,
/// was canceled with Esc or failed.
@MainActor @Observable final class CaptureFeature {
  let screenCapture = ScreenCapture()
  /// The one captures folder, injected into the views that show captures. nil without a store.
  private(set) var folder: URL?
  @ObservationIgnored let overlay = CaptureOverlay()
  @ObservationIgnored private var pipeline: DictationPipeline?
  @ObservationIgnored private var tasks: [Task<Void, Never>] = []
  @ObservationIgnored private var gate = CaptureGate(enabled: false)
  @ObservationIgnored private var hotkeys: Hotkeys?
  @ObservationIgnored private lazy var pill = CapturePillPanel(
    remove: { [weak self] fileName in
      guard let self, let session else { return }
      pipeline?.removeCapture(fileName, from: session)
    },
    stop: { [weak self] in self?.stopVideo() },
    discard: { [weak self] in self?.discardVideo() })
  @ObservationIgnored private var session: SessionID?
  /// The video recording now, from its pick until it ends. A dictation records any number of
  /// videos, one at a time.
  @ObservationIgnored private var video: (id: UUID, recorder: VideoRecorder)?
  @ObservationIgnored private var shown = CapturePillState()

  init() {
    overlay.onStopVideo = { [weak self] in self?.stopVideo() }
    overlay.onSelect = { [weak self] selection in
      guard let self, let pipeline, let session else { return }
      switch selection.mode {
      case .screenshot:
        Self.shoot(selection, into: pipeline, session: session)
      case .video:
        shown.videoPicked()
        let id = UUID()
        let recorder = Self.record(
          selection, into: pipeline, session: session,
          onStart: { [weak self] startedAt in
            Task { @MainActor in self?.videoDidStart(id, at: startedAt) }
          },
          onEnd: { [weak self] in
            Task { @MainActor in self?.videoDidEnd(id) }
          })
        video = (id, recorder)
      }
    }
  }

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

  /// Starts listening to the Capture key and the session's captures.
  func attach(hotkeys: Hotkeys, pipeline: DictationPipeline) {
    self.hotkeys = hotkeys
    self.pipeline = pipeline
    setEnabled(screenCapture.enabled)
    screenCapture.onEnabledChange = { [weak self] on in
      self?.setEnabled(on)
      if !on { self?.endDictationCapture() }
    }
    overlay.onShownChange = { [weak hotkeys] up in
      hotkeys?.setCaptureOverlayUp(up)
      if up { CaptureSource.prefetch() }
    }
    tasks.append(
      Task { [weak self] in
        for await (key, pressedAt) in hotkeys.captureKeys { self?.handle(key, at: pressedAt) }
      })
    tasks.append(
      Task { [weak self] in
        for await saved in pipeline.sessionCaptures { self?.capturesChanged(saved) }
      })
  }

  func stop() {
    for task in tasks { task.cancel() }
    tasks = []
  }

  /// The one owner of the switch: the matcher arms on the tap thread, the gate on the main actor.
  private func setEnabled(_ on: Bool) {
    hotkeys?.setCaptureEnabled(on)
    gate.enabled = on
  }

  func didUpdate(_ update: DictationUpdate) {
    session = update.session
    gate.phaseDidChange(to: update.phase)
    if !gate.admitsPress { endDictationCapture() }
  }

  private func handle(_ key: CaptureKey, at pressedAt: HostTime) {
    guard gate.admitsPress else { return }
    let label = hotkeys?.bindings.trigger(for: .capture)?.label
    overlay.keyLabel = label
    pill.keyLabel = label
    overlay.handle(key, at: pressedAt)
  }

  /// The Stop wing or the Capture key: the video ends and is pasted with the dictation.
  private func stopVideo() {
    video?.recorder.stop()
  }

  /// The Stop wing's trash, confirmed: the video ends and its file is deleted.
  private func discardVideo() {
    video?.recorder.discard()
  }

  private func capturesChanged(_ captures: [DictationCore.ScreenCapture]) {
    shown.capturesChanged(CaptureTally(captures, in: folder))
    capturesDidChange(shown.tally)
  }

  private func videoDidStart(_ id: UUID, at date: Date) {
    guard video?.id == id else { return }
    shown.videoStarted(at: date)
    capturesDidChange(shown.tally)
  }

  /// The cap, the Stop in the macOS menu bar or a failure ends the video while the dictation goes
  /// on; the pill stops counting. A video still ending after the capture switch went off and on
  /// must not end the next one.
  private func videoDidEnd(_ id: UUID) {
    guard video?.id == id else { return }
    video = nil
    overlay.endRecording()
    shown.videoEnded()
    capturesDidChange(shown.tally)
  }

  /// What the dictation has captured so far, from the screenshot and video work.
  func capturesDidChange(_ tally: CaptureTally) {
    guard gate.admitsPress else { return }
    pill.update(tally)
  }

  func notchDidMove(to anchor: NotchAnchor?) {
    pill.follow(anchor)
  }

  private func endDictationCapture() {
    overlay.dismiss()
    video?.recorder.stop()
    video = nil
    shown = CapturePillState()
    pill.update(.empty)
  }

  /// A Screenshot-mode pick: the still is taken and saved to the session. Video picks belong to the recorder.
  static func shoot(_ selection: CaptureSelection, into pipeline: DictationPipeline, session: SessionID) {
    pipeline.addScreenshot(
      to: session, selectedAt: .now(), source: selection.source,
      take: { _ in
        let image = try await Screenshotter.take(selection)
        return try await Screenshotter.png(image)
      })
  }

  /// A Video-mode pick: records into the session until `stop()` on the returned recorder or
  /// the cap. The paste waits for the sealed file.
  static func record(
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
