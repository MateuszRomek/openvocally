#if FEATURE_CAPTURE
  import DictationCore

  /// Decides on the main actor whether a Capture key press may still move the overlay. The
  /// hotkey matcher arms the key on the event tap thread, so a press can reach the main actor
  /// after an Esc, a stop or the switch going off has already dismissed the overlay; such a
  /// press must not reopen it.
  public struct CaptureGate: Sendable, Equatable {
    public var enabled: Bool
    private var phase = DictationPhase.idle

    public init(enabled: Bool) {
      self.enabled = enabled
    }

    public mutating func phaseDidChange(to phase: DictationPhase) {
      self.phase = phase
    }

    public var admitsPress: Bool {
      guard enabled else { return false }
      switch phase {
      case .starting(.toggle), .recording(.toggle): return true
      default: return false
      }
    }
  }
#endif
