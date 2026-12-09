#if FEATURE_CAPTURE
  import CoreGraphics
  import Foundation
  import SwiftUI

  /// The capture overlay's colours, strokes and opacities for one mode and one contrast setting.
  /// Every value is a token: the overlay itself holds no literal opacity or width.
  public struct CaptureStyle: Equatable, Sendable {
    /// The edge colour: white for a screenshot, system red for a video.
    public enum Edge: Sendable, Equatable { case screenshot, video }

    public var edge: Edge
    var dim: Double
    var edgeOpacity: Double
    var edgeWidth: CGFloat
    /// The black stroke directly outside the edge, so a white edge reads on a white window.
    var hairlineOpacity: Double
    var hairlineWidth: CGFloat
    var chipFill: Double
    var chipBorderOpacity: Double
    var chipBorderWidth: CGFloat
    var flashPeak: Double

    public static func resolve(
      _ edge: Edge, increasedContrast: Bool, reduceTransparency: Bool = false
    ) -> CaptureStyle {
      let ic = increasedContrast
      return CaptureStyle(
        edge: edge,
        dim: ic ? 0.55 : 0.35,
        edgeOpacity: edge == .video || ic ? 1 : 0.95,
        edgeWidth: ic ? 3 : 2,
        hairlineOpacity: ic ? 0.7 : 0.35,
        hairlineWidth: ic ? 1.5 : 1,
        chipFill: ic || reduceTransparency ? 1 : 0.72,
        chipBorderOpacity: ic ? 0.6 : 0,
        chipBorderWidth: ic ? 1 : 0,
        flashPeak: ic ? 0.4 : 0.25)
    }

    /// An area under the smallest pick draws its edge at this share of its opacity.
    static let tooSmallEdgeFactor = 0.5
    /// Estimated, not measured: CGWindowList reports no corner radius, and macOS 26 windows
    /// vary. Measure on 26.x before trusting it.
    public static let windowRadius: CGFloat = 10
    static let chipHeight: CGFloat = 22
    static let chipPadding: CGFloat = 8
    /// The gap between a target's edge and its chip.
    static let chipOffset: CGFloat = 8
    /// The gap between the menu bar or the Dock and a display's chip.
    static let chipInset: CGFloat = 24
    static let flashFade: TimeInterval = 0.14
    /// A strong ease-out: the flash drops fast, then lingers.
    static let flashCurve = UnitCurve.bezier(
      startControlPoint: UnitPoint(x: 0.23, y: 1), endControlPoint: UnitPoint(x: 0.32, y: 1))
    static let flashHoldReduced: TimeInterval = 0.1
    /// How long `✓ Added` replaces a chip after a pick.
    public static let confirmDuration: Duration = .milliseconds(900)
    /// After a pick the bar and overlay stay this long, so the pick's flash is seen.
    public static let pickCloseDelay: Duration = .milliseconds(140)
  }

  /// The text of the chip beside a capture target. Sizes are in points.
  public enum CaptureChipText {
    public static func size(_ size: CGSize) -> String {
      "\(Int(size.width.rounded()))×\(Int(size.height.rounded()))"
    }

    /// The window's app name and the size when the name is known, else the size alone.
    public static func window(_ size: CGSize, app: String?) -> String {
      guard let app, !app.isEmpty else { return Self.size(size) }
      return "\(app) · \(Self.size(size))"
    }

    public static func area(_ size: CGSize, tooSmall: Bool) -> String {
      tooSmall ? "Too small" : Self.size(size)
    }

    public static func display(_ size: CGSize) -> String { "Display · \(Self.size(size))" }

    /// `✓ Added` on a session's first pick, `✓ 2 added` on the second, and so on.
    public static func added(_ count: Int) -> String { count > 1 ? "✓ \(count) added" : "✓ Added" }
  }
#endif
