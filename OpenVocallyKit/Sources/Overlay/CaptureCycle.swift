#if FEATURE_CAPTURE
  import DictationCore

  /// The one way to step the capture overlay, shared by the Capture key and a click on the
  /// capture pill, so both pass the same gate and move the same cycle.
  @MainActor public final class CaptureCycle {
    public var gate = CaptureGate(enabled: false)
    private let advance: (HostTime) -> Void

    public init(advance: @escaping (HostTime) -> Void) {
      self.advance = advance
    }

    public func press(at pressedAt: HostTime) {
      guard gate.admitsPress else { return }
      advance(pressedAt)
    }
  }
#endif
