import SwiftUI

/// The pill and the drop as one path around the top centre of its rect, with a neck while they are
/// close enough to touch.
struct PillShape: Shape {
  let pose: PillPose

  private static let neck = LiquidNeck.Style(
    fillet: 6, breaks: 5, clears: 7.6, nearFoot: 7, farFoot: 7, breakPoint: 0.5)

  func path(in rect: CGRect) -> Path {
    let pill = pose.pill
    let radius = PillPose.radius(of: pill)
    var path = Path(roundedRect: pill, cornerRadius: radius, style: .circular)
    if pose.showsDrop {
      let drop = pose.drop
      let dropRadius = PillPose.radius(of: drop)
      path = path.union(Path(roundedRect: drop, cornerRadius: dropRadius, style: .circular))
      path = path.union(
        Self.neck(
          from: CGPoint(x: pill.maxX - radius, y: radius), radius,
          to: CGPoint(x: drop.minX + dropRadius, y: drop.minY + dropRadius), dropRadius))
    }
    return path.applying(CGAffineTransform(translationX: rect.midX, y: rect.minY))
  }

  private static func neck(
    from a: CGPoint, _ aRadius: CGFloat, to b: CGPoint, _ bRadius: CGFloat
  ) -> Path {
    let angle = atan2(b.y - a.y, b.x - a.x)
    let skin = LiquidNeck(
      near: .init(flat: 0, radius: aRadius), far: .init(flat: 0, radius: bRadius), style: neck)
    return skin.path(gap: hypot(b.x - a.x, b.y - a.y) - aRadius - bRadius).applying(
      CGAffineTransform(translationX: a.x, y: a.y).rotated(by: angle - .pi / 2)
        .translatedBy(x: 0, y: aRadius))
  }
}

/// The skin between the pill and the edge it flows out of.
struct EdgeNeck: Shape {
  let pillTop: CGFloat
  let pillWidth: CGFloat
  let placement: PillPlacement

  func path(in rect: CGRect) -> Path {
    LiquidNeck(edgeOf: placement, pillWidth: pillWidth).path(gap: pillTop - placement.origin)
      .applying(CGAffineTransform(translationX: rect.midX, y: placement.origin))
  }
}

extension LiquidNeck {
  init(edgeOf placement: PillPlacement, pillWidth: CGFloat) {
    let radius = OverlayMetrics.pillHeight / 2
    // A pill wider than the notch keeps its fillets inside itself, never beside the hardware.
    let room = placement.housing == .notch ? placement.housingWidth / 2 - 2 * radius : .infinity
    let islandRadius = (placement.origin - placement.hiddenTop) / 2
    self.init(
      near: placement.housing == .island
        ? Face(flat: placement.housingWidth / 2 - islandRadius, radius: islandRadius) : .edge,
      far: Face(flat: min(pillWidth / 2 - radius, room), radius: radius),
      style: .drip(over: placement.restingTop - placement.origin))
  }
}

extension LiquidNeck.Style {
  /// A longer way to rest stretches a bigger drop, and both ends are gone before the pill rests.
  fileprivate static func drip(over fall: CGFloat) -> Self {
    Self(
      fillet: 6 + fall / 8, breaks: fall * 0.55, clears: fall * 0.96, nearFoot: 8 + fall / 5, farFoot: 6.5,
      breakPoint: 0.75)
  }
}

struct BelowLine: Shape {
  let y: CGFloat

  func path(in rect: CGRect) -> Path {
    Path(CGRect(x: rect.minX - 1000, y: rect.minY + y, width: rect.width + 2000, height: 2000))
  }
}

struct CheckShape: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY + rect.height * 0.54))
    path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.minY + rect.height * 0.8))
    path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.9, y: rect.minY + rect.height * 0.22))
    return path
  }
}
