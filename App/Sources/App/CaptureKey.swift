#if FEATURE_CAPTURE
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
    private lazy var cycle = CaptureCycle { [overlay] in overlay.advance(pressedAt: $0) }
    private lazy var pill = CapturePillPanel(cycle: cycle)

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

    func phaseDidChange(to phase: DictationPhase) {
      cycle.gate.phaseDidChange(to: phase)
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
  }
#endif
