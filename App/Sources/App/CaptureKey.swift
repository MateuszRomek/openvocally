#if FEATURE_CAPTURE
  import DictationCore
  import Hotkeys
  import Overlay

  /// Connects the Capture key to its overlay. The key is armed by the hotkey matcher only during
  /// a toggle dictation with the switch on; the overlay goes away as soon as that dictation
  /// leaves recording, whether it stopped, was canceled with Esc or failed.
  @MainActor final class CaptureKey {
    let overlay = CaptureOverlay()

    func run(_ hotkeys: Hotkeys, switch screenCapture: ScreenCapture) async {
      hotkeys.setCaptureEnabled(screenCapture.enabled)
      screenCapture.onEnabledChange = { [overlay] on in
        hotkeys.setCaptureEnabled(on)
        if !on { overlay.dismiss() }
      }
      for await pressedAt in hotkeys.captureKeys {
        overlay.advance(pressedAt: pressedAt)
      }
    }

    func phaseDidChange(to phase: DictationPhase) {
      switch phase {
      case .starting(.toggle), .recording(.toggle): break
      default: overlay.dismiss()
      }
    }
  }
#endif
