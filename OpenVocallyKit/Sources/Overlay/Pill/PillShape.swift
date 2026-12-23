import SwiftUI

/// The pill and the drop as one path around the top centre of its rect, with a neck while they are
/// close enough to touch.
struct PillShape: Shape {
  let pose: PillPose

  private static let reach: CGFloat = 6.5

  func path(in rect: CGRect) -> Path {
    let pill = pose.pill
    let radius = PillPose.radius(of: pill)
    var path = Path(roundedRect: pill, cornerRadius: radius, style: .circular)
    if pose.showsDrop {
      let drop = pose.drop
      let dropRadius = PillPose.radius(of: drop)
      path = path.union(Path(roundedRect: drop, cornerRadius: dropRadius, style: .circular))
      let neck = Self.neck(
        from: CGPoint(x: pill.maxX - radius, y: radius), radius,
        to: CGPoint(x: drop.minX + dropRadius, y: drop.minY + dropRadius), dropRadius)
      if let neck { path = path.union(neck) }
    }
    return path.applying(CGAffineTransform(translationX: rect.midX, y: rect.minY))
  }

  /// The skin between two circles. It thins as the gap opens and is gone past `reach`.
  private static func neck(
    from a: CGPoint, _ aRadius: CGFloat, to b: CGPoint, _ bRadius: CGFloat
  ) -> Path? {
    let distance = hypot(b.x - a.x, b.y - a.y)
    let gap = distance - aRadius - bRadius
    guard distance > abs(aRadius - bRadius) + 0.5, gap < reach else { return nil }
    let hold = min(1, 1 - gap / reach)
    let angle = atan2(b.y - a.y, b.x - a.x)
    let spread = 0.25 + 0.6 * hold
    func point(_ center: CGPoint, _ radius: CGFloat, _ angle: CGFloat) -> CGPoint {
      CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }
    let waist = min(aRadius, bRadius) * 0.62 * hold * hold
    let middle = point(a, aRadius + gap / 2, angle)
    var path = Path()
    path.move(to: point(a, aRadius, angle - spread))
    path.addQuadCurve(
      to: point(b, bRadius, angle + .pi + spread), control: point(middle, waist, angle - .pi / 2))
    path.addLine(to: point(b, bRadius, angle + .pi - spread))
    path.addQuadCurve(
      to: point(a, aRadius, angle + spread), control: point(middle, waist, angle + .pi / 2))
    path.closeSubpath()
    return path
  }
}

/// The neck between the pill and the edge it flows out of. It thins as the gap opens and is gone
/// before the pill comes to rest.
struct EdgeNeck: Shape {
  let pillTop: CGFloat
  let pillWidth: CGFloat
  let placement: PillPlacement

  private static let breaks = 0.92
  /// Narrower than the island, whose round ends would let a wider foot show.
  private static let islandWidth: CGFloat = 34

  func path(in rect: CGRect) -> Path {
    let origin = placement.origin
    let reach = (pillTop - origin) / (placement.restingTop - origin)
    var path = Path()
    guard reach > -1, reach < Self.breaks else { return path }
    let width = placement.housing == .island ? min(pillWidth, Self.islandWidth) : pillWidth
    let thin = 1 - max(0, reach) / Self.breaks
    let foot = min(width / 2, 30) * (0.55 + 0.45 * thin)
    let waist = foot * thin * thin * 0.7
    let lower = pillTop + OverlayMetrics.pillHeight / 2
    let middle = (origin + pillTop) / 2 + 2
    for side: CGFloat in [-1, 1] {
      path.move(to: CGPoint(x: rect.midX, y: origin))
      path.addLine(to: CGPoint(x: rect.midX + side * foot * 1.3, y: origin))
      path.addQuadCurve(
        to: CGPoint(x: rect.midX + side * waist, y: middle),
        control: CGPoint(x: rect.midX + side * waist, y: origin + 1))
      path.addQuadCurve(
        to: CGPoint(x: rect.midX + side * foot * 0.8, y: lower),
        control: CGPoint(x: rect.midX + side * waist, y: pillTop + 2))
      path.addLine(to: CGPoint(x: rect.midX, y: lower))
      path.closeSubpath()
    }
    return path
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
