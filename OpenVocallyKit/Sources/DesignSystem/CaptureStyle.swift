import CoreGraphics
import Foundation
import SwiftUI

/// The capture overlay's colours, strokes and opacities for one mode and one contrast setting.
/// Every value is a token: the overlay itself holds no literal opacity or width.
public struct CaptureStyle: Equatable, Sendable {
  /// A screenshot's edge is white, a video's system red.
  public enum Mode: Sendable, Equatable { case screenshot, video }

  public var mode: Mode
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
  /// The key and the other mode's icon in the label, quieter than the mode.
  var hintOpacity: Double
  var flashPeak: Double

  public static func resolve(
    _ mode: Mode, increasedContrast: Bool, reduceTransparency: Bool = false
  ) -> CaptureStyle {
    let ic = increasedContrast
    return CaptureStyle(
      mode: mode,
      dim: ic ? 0.55 : 0.35,
      edgeOpacity: mode == .video || ic ? 1 : 0.95,
      edgeWidth: ic ? 3 : 2,
      hairlineOpacity: ic ? 0.7 : 0.35,
      hairlineWidth: ic ? 1.5 : 1,
      chipFill: ic || reduceTransparency ? 1 : 0.72,
      chipBorderOpacity: ic ? 0.6 : 0,
      chipBorderWidth: ic ? 1 : 0,
      hintOpacity: ic ? 1 : 0.7,
      flashPeak: ic ? 0.4 : 0.25)
  }

  /// An area under the smallest pick draws its edge at this share of its opacity.
  static let tooSmallEdgeFactor = 0.5
  static let labelHeight: CGFloat = 28
  static let labelRadius: CGFloat = 8
  static let labelPadding: CGFloat = 10
  static let labelSpacing: CGFloat = 6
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
