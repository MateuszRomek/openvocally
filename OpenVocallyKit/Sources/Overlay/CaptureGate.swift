import DictationCore

/// Decides on the main actor whether a Capture key press may still move the overlay. The
/// hotkey matcher arms the key on the event tap thread, so a press can reach the main actor
/// after an Esc, a stop or the switch going off has already dismissed the overlay; such a
/// press must not reopen it.
struct CaptureGate: Sendable, Equatable {
  var enabled: Bool
  private var phase = DictationPhase.idle

  init(enabled: Bool) {
    self.enabled = enabled
  }

  mutating func phaseDidChange(to phase: DictationPhase) {
    self.phase = phase
  }

  var admitsPress: Bool {
    enabled && phase.admitsCapture
  }
}
