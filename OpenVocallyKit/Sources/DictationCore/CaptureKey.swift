/// A key that drives the capture overlay. Only `.capture` works with the overlay down; the
/// others are taken while it is up and type as usual otherwise.
public enum CaptureKey: Sendable, Equatable {
  /// The Capture key: opens the overlay, switches its mode, or stops a recording video.
  case capture
  /// S or V.
  case mode(CaptureMode)
  /// Esc: the overlay closes and the dictation goes on.
  case close
}
