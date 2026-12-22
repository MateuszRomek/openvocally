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
  /// The Screenshot label and the size chip; the Video label is always solid red.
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
  static let labelHeight: CGFloat = 28
  static let labelRadius: CGFloat = 8
  static let labelPadding: CGFloat = 10
  static let labelSpacing: CGFloat = 6
  /// The key and the other mode's icon, quieter than the mode.
  static func labelHint(increasedContrast: Bool) -> Double { increasedContrast ? 1 : 0.7 }
  /// From the pointer to the label's near corner, clear of the crosshair.
  static let labelOffset = CGSize(width: 16, height: 18)
  static let chipHeight: CGFloat = 22
  static let chipPadding: CGFloat = 8
  /// Between the label and the size chip.
  static let chipGap: CGFloat = 4
  static let flashFade: TimeInterval = 0.14
  /// A strong ease-out: the flash drops fast, then lingers.
  static let flashCurve = UnitCurve.bezier(
    startControlPoint: UnitPoint(x: 0.23, y: 1), endControlPoint: UnitPoint(x: 0.32, y: 1))
  static let flashHoldReduced: TimeInterval = 0.1
  /// After a screenshot the overlay stays this long, so its flash is seen.
  public static let pickCloseDelay: Duration = .milliseconds(140)
}
