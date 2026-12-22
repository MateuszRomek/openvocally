import CoreGraphics

/// A window on screen when a capture is taken: its owning app and frame in global points.
/// Windows of this app are never listed.
public struct CaptureWindow: Sendable, Equatable {
  public let frame: CGRect
  /// The owning app's name, when the window list gives it without Screen Recording.
  public let app: String?

  public init(frame: CGRect, app: String? = nil) {
    self.app = app
    self.frame = frame
  }
}

extension CaptureSelection.Target {
  /// The share of an area one app must cover to name it.
  static let areaShareToName = 0.5
  /// Samples per side of an area's grid.
  static let areaSamples = 24

  /// The name a capture of this area is shown under: the app that covers most of it, when it
  /// covers at least half. `windows` are front to back.
  public func sourceName(windows: [CaptureWindow]) -> String? {
    guard !rect.isEmpty else { return nil }
    let side = Self.areaSamples
    var tally: [String: Int] = [:]
    for row in 0..<side {
      for column in 0..<side {
        let point = CGPoint(
          x: rect.minX + rect.width * (CGFloat(column) + 0.5) / CGFloat(side),
          y: rect.minY + rect.height * (CGFloat(row) + 0.5) / CGFloat(side))
        guard let app = windows.first(where: { $0.frame.contains(point) })?.app else { continue }
        tally[app, default: 0] += 1
      }
    }
    guard let best = tally.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
    return Double(best.value) >= Self.areaShareToName * Double(side * side) ? best.key : nil
  }
}
