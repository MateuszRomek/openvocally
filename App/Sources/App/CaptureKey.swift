#if FEATURE_CAPTURE
  import Dictation
  import Foundation
  import DictationCore
  import Hotkeys
  import Overlay
  import OverlayCore

  /// Connects the Capture key and the capture pill to the overlay. The key is armed by the
  /// hotkey matcher only during a toggle dictation with the switch on; the overlay and the pill
  /// go away as soon as that dictation leaves recording, whether it stopped, was canceled with
  /// Esc or failed.
  @MainActor final class CaptureKey {
    let overlay = CaptureOverlay()
    var pipeline: DictationPipeline? {
      didSet {
        capturesTask?.cancel()
        guard let captures = pipeline?.sessionCaptures else { return }
        capturesTask = Task { [weak self] in
          for await saved in captures { self?.capturesChanged(saved) }
        }
      }
    }
    private var capturesTask: Task<Void, Never>?
    /// The captures folder, for the pill's thumbnail. nil without a capture store.
    var capturesFolder: URL?
    private lazy var cycle = CaptureCycle { [weak self, overlay] pressedAt in
      overlay.keyHint = self?.hotkeys?.bindings.trigger(for: .capture)?.label
      Self.advance(overlay, pressedAt: pressedAt)
    }
    private var hotkeys: Hotkeys?
    private lazy var pill = CapturePillPanel(cycle: cycle)
    private var session: SessionID?
    /// The dictation's one video, from its pick until the dictation leaves recording.
    private var video: VideoRecorder?
    private var shown = CapturePillState()

    init() {
      overlay.onDismiss = { Screenshotter.discard() }
      overlay.onSelect = { [weak self] selection in
        guard let self, let pipeline, let session else { return }
        switch selection.mode {
        case .screenshot:
          Self.shoot(selection, overlay: overlay, into: pipeline, session: session)
        case .video:
          guard video == nil else { return }
          overlay.holdRecording()
          overlay.offersVideo = false
          shown.videoPicked()
          video = Self.record(
            selection, into: pipeline, session: session,
            onStart: { [weak self] startedAt in
              Task { @MainActor in self?.videoDidStart(at: startedAt, in: session) }
            },
            onEnd: { [weak self] in
              Task { @MainActor in self?.videoDidEnd(in: session) }
            })
        }
      }
    }

    func run(_ hotkeys: Hotkeys, switch screenCapture: ScreenCapture) async {
      self.hotkeys = hotkeys
      setEnabled(screenCapture.enabled)
      screenCapture.onEnabledChange = { [weak self] on in
        self?.setEnabled(on)
        if !on { self?.endCycle() }
      }
      for await pressedAt in hotkeys.captureKeys {
        cycle.press(at: pressedAt)
      }
    }

    /// The one owner of the switch: the matcher arms on the tap thread, the gate on the main actor.
    private func setEnabled(_ on: Bool) {
      hotkeys?.setCaptureEnabled(on)
      cycle.gate.enabled = on
    }

    func didUpdate(_ update: DictationUpdate) {
      session = update.session
      cycle.gate.phaseDidChange(to: update.phase)
      if !cycle.gate.admitsPress { endCycle() }
    }

    private func capturesChanged(_ captures: [DictationCore.ScreenCapture]) {
      shown.screenshotsChanged(CaptureTally(captures, in: capturesFolder))
      capturesDidChange(shown.tally)
    }

    private func videoDidStart(at date: Date, in session: SessionID) {
      guard video != nil, session == self.session else { return }
      shown.videoStarted(at: date)
      capturesDidChange(shown.tally)
    }

    /// The cap or a failure ends the video while the dictation goes on; the pill stops counting.
    private func videoDidEnd(in session: SessionID) {
      guard session == self.session else { return }
      overlay.endRecording()
      shown.videoEnded()
      capturesDidChange(shown.tally)
    }

    /// What the dictation has captured so far, from the screenshot and video work.
    func capturesDidChange(_ tally: CaptureTally) {
      guard cycle.gate.admitsPress else { return }
      pill.update(tally)
    }

    func notchDidMove(to anchor: NotchAnchor?) {
      pill.follow(anchor)
    }

    private func endCycle() {
      overlay.endRecording()
      overlay.dismiss()
      overlay.offersVideo = true
      video?.stop()
      video = nil
      shown = CapturePillState()
      pill.update(.empty)
    }

    /// A Capture key press or a pill click. Opening the overlay queries the shareable content once for the
    /// session's picks, after the panels are up so the query sees them.
    static func advance(_ overlay: CaptureOverlay, pressedAt: HostTime) {
      let wasShown = !overlay.shownDisplays.isEmpty
      overlay.advance(pressedAt: pressedAt)
      if !wasShown, !overlay.shownDisplays.isEmpty { Screenshotter.prefetch() }
    }

    /// A Screenshot-mode pick: the still is taken and saved to the session. Video picks belong to the recorder.
    static func shoot(
      _ selection: CaptureSelection, overlay: CaptureOverlay, into pipeline: DictationPipeline,
      session: SessionID
    ) {
      guard selection.mode == .screenshot else { return }
      let excluded = overlay.windowNumbers
      pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in
        let image = try await Screenshotter.take(selection, excluding: excluded)
        return try await Screenshotter.png(image)
      }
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
      let recorder = VideoRecorder(selection, cap: cap, onStart: onStart, onEnd: onEnd)
      let task = pipeline.addVideo(to: session) { url in
        try await recorder.record(to: url, selectedAt: selectedAt)
      }
      Task {
        guard await task.value != nil, let stoppedAt = recorder.stoppedAt else { return }
        VideoRecorder.sealed(since: stoppedAt)
      }
      return recorder
    }
  }
#endif
