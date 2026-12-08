#if FEATURE_CAPTURE
  import DictationCore
  import Hotkeys
  import Overlay

  /// Connects the Capture key to its overlay. The key is armed by the hotkey matcher only during
  /// a toggle dictation with the switch on; the overlay goes away as soon as that dictation
  /// leaves recording, whether it stopped, was canceled with Esc or failed.
  @MainActor final class CaptureKey {
    let overlay = CaptureOverlay()
    private var gate = CaptureGate(enabled: false)

    func run(_ hotkeys: Hotkeys, switch screenCapture: ScreenCapture) async {
      gate.enabled = screenCapture.enabled
      hotkeys.setCaptureEnabled(screenCapture.enabled)
      screenCapture.onEnabledChange = { [weak self] on in
        hotkeys.setCaptureEnabled(on)
        self?.gate.enabled = on
        if !on { self?.overlay.dismiss() }
      }
      for await pressedAt in hotkeys.captureKeys where gate.admitsPress {
        overlay.advance(pressedAt: pressedAt)
      }
    }

    func phaseDidChange(to phase: DictationPhase) {
      gate.phaseDidChange(to: phase)
      if !gate.admitsPress { overlay.dismiss() }
    }
  }
#endif
