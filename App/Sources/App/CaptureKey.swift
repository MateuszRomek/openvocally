#if FEATURE_CAPTURE
  import Dictation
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
    var pipeline: DictationPipeline?
    private lazy var cycle = CaptureCycle { [overlay] in overlay.advance(pressedAt: $0) }
    private lazy var pill = CapturePillPanel(cycle: cycle)
    private var session: SessionID?

    init() {
      overlay.onSelect = { [weak self] selection in
        guard let self, let pipeline, let session else { return }
        Self.shoot(selection, overlay: overlay, into: pipeline, session: session)
      }
    }

    func run(_ hotkeys: Hotkeys, switch screenCapture: ScreenCapture) async {
      cycle.gate.enabled = screenCapture.enabled
      hotkeys.setCaptureEnabled(screenCapture.enabled)
      screenCapture.onEnabledChange = { [weak self] on in
        hotkeys.setCaptureEnabled(on)
        self?.cycle.gate.enabled = on
        if !on { self?.endCycle() }
      }
      for await pressedAt in hotkeys.captureKeys {
        cycle.press(at: pressedAt)
      }
    }

    func didUpdate(_ update: DictationUpdate) {
      session = update.session
      cycle.gate.phaseDidChange(to: update.phase)
      if !cycle.gate.admitsPress { endCycle() }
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
      overlay.dismiss()
      pill.update(.empty)
    }

    /// A Screenshot-mode pick: the still is taken and shown frozen in the overlay, then saved
    /// to the session. Video picks belong to the recorder.
    static func shoot(
      _ selection: CaptureSelection, overlay: CaptureOverlay, into pipeline: DictationPipeline,
      session: SessionID
    ) {
      guard selection.mode == .screenshot else { return }
      let excluded = overlay.windowNumbers
      pipeline.addScreenshot(to: session, selectedAt: .now()) {
        let shot = try await Screenshotter.take(selection, excluding: excluded)
        await overlay.freeze(shot.image, in: shot.frame)
        return try await Screenshotter.png(shot.image)
      }
    }
  }
#endif
