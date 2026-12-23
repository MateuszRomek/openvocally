import OverlayCore
import SwiftUI

struct PillPose: Hashable {
  /// 0 hidden, 1 at rest.
  var emerged: CGFloat
  var width: CGFloat
  /// 0 inside the pill, 1 beside it.
  var dropOut: CGFloat
  var dropSize: CGSize

  private static let bead: CGFloat = 22
  private static let beadInset: CGFloat = 29
  private static let numberReach: CGFloat = 8
}

extension PillPose {
  @MainActor init(resting drawing: PillDrawing) {
    self.init(
      emerged: drawing.isShown ? 1 : 0, width: drawing.width, dropOut: drawing.scene.drop == nil ? 0 : 1,
      dropSize: drawing.dropSize)
  }

  /// The pill as `placement` lets it draw, so no shape shows beside an island that hides it.
  func fitted(to placement: PillPlacement) -> PillPose {
    var pose = self
    pose.width = placement.width(width, emerged: emerged)
    return pose
  }

  /// Around the pill's top centre.
  var pill: CGRect {
    CGRect(x: -width / 2, y: 0, width: width, height: OverlayMetrics.pillHeight)
  }

  /// Around the pill's top centre. It covers the bead while the drop is inside the pill.
  var drop: CGRect {
    let width = Self.bead + (dropSize.width - Self.bead) * dropOut
    let height = Self.bead + (dropSize.height - Self.bead) * dropOut
    let x = pill.maxX - Self.beadInset + (Self.beadInset + OverlayMetrics.pillGap) * dropOut
    return CGRect(
      x: x, y: (OverlayMetrics.pillHeight - Self.bead) / 2 * (1 - dropOut), width: width, height: height)
  }

  var showsDrop: Bool { dropOut > 0.001 }

  static func radius(of rect: CGRect) -> CGFloat { min(OverlayMetrics.pillHeight, rect.height) / 2 }

  var dropScale: CGFloat {
    (Self.bead + (OverlayMetrics.pillHeight - Self.bead) * dropOut) / OverlayMetrics.pillHeight
  }

  /// Gone once the drop has grown by `numberReach`, while the first row of the list is still faint.
  var numberOpacity: Double {
    min(1, max(0, 1 - (dropSize.width - OverlayMetrics.pillHeight) / Self.numberReach))
  }

  var dropContentOpacity: Double { min(1, max(0, (dropOut - 0.45) / 0.45)) }

  /// While the pill leaves, its content is gone before the housing cuts it. A press brings it back at
  /// full opacity.
  func contentOpacity(isShown: Bool, on placement: PillPlacement) -> Double {
    isShown ? 1 : min(1, max(0, (emerged - placement.clear) / (1 - placement.clear)))
  }

  /// The rim and the shadow belong to a pill that has left the edge.
  var freedom: Double { min(1, max(0, (emerged - 0.6) / 0.4)) }
}

/// The shapes as drawn, in the pill view's coordinates, so its panel takes clicks only on them.
struct PillShapes: Equatable, Sendable {
  let pill: CGRect?
  let drop: CGRect?

  static let none = PillShapes(pill: nil, drop: nil)

  private init(pill: CGRect?, drop: CGRect?) {
    self.pill = pill
    self.drop = drop
  }

  init(_ pose: PillPose, placement: PillPlacement) {
    guard let pill = placement.visiblePill(width: pose.width, emerged: pose.emerged) else {
      self = .none
      return
    }
    let middle = OverlayMetrics.pillCanvas.width / 2
    self.pill = pill.offsetBy(dx: middle, dy: 0)
    guard pose.showsDrop else {
      drop = nil
      return
    }
    let edge = CGRect(
      x: 0, y: placement.clipTop, width: OverlayMetrics.pillCanvas.width,
      height: OverlayMetrics.pillCanvas.height)
    let visible = pose.fitted(to: placement).drop
      .offsetBy(dx: middle, dy: placement.top(emerged: pose.emerged)).intersection(edge)
    drop = visible.isEmpty ? nil : visible
  }

  func target(at point: CGPoint) -> HoverTarget? {
    if Self.contains(point, in: pill) { return .pill }
    return Self.contains(point, in: drop) ? .drop : nil
  }

  private static func contains(_ point: CGPoint, in rect: CGRect?) -> Bool {
    guard let rect else { return false }
    return Path(roundedRect: rect, cornerRadius: PillPose.radius(of: rect), style: .circular).contains(point)
  }
}
