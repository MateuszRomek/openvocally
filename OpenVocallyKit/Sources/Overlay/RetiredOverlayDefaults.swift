import Foundation

/// Settings from the island overlay, which the notch replaced, and from the capture bar, which
/// the Capture key's double press replaced. Removed at launch so an upgraded install does not
/// keep values nothing reads.
public enum RetiredOverlayDefaults {
  /// The overlay style (notch or island), the island's screen edge, and the capture bar's last
  /// mode, last target and place on each display.
  static let keys = [
    "overlayStyle", "overlayPlacement", "captureBarMode", "captureBarTarget", "captureBarPositions",
  ]

  /// Idempotent, so it runs on every launch without tracking whether it already ran.
  public static func remove(from defaults: UserDefaults) {
    for key in keys {
      defaults.removeObject(forKey: key)
    }
  }
}
