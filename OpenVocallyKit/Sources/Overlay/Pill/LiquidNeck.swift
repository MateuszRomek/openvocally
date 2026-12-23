import SwiftUI

/// The skin between two black bodies that flow apart. It follows from the gap alone, so a move that
/// turns around halfway needs no memory: fillets while the bodies overlap, then a waist that thins,
/// one break, and two ends that draw back.
///
/// `y` runs from the near body's face, at 0, to the far body's, at `gap`. `x` runs outward from the
/// line through both middles, and the skin is the same on both sides of it.
struct LiquidNeck {
  /// The face a body turns to the other: a flat stretch with a round corner at each end.
  struct Face {
    /// Half the flat stretch.
    let flat: CGFloat
    let radius: CGFloat

    static let edge = Face(flat: .infinity, radius: .infinity)

    /// How far the outline lies behind the face at `x`, and its slope there as an angle.
    fileprivate func outline(at x: CGFloat) -> (depth: CGFloat, angle: CGFloat) {
      guard x > flat else { return (0, 0) }
      let angle = asin(min(1, (x - flat) / radius))
      return (radius * (1 - cos(angle)), angle)
    }
  }

  struct Style {
    let fillet: CGFloat
    /// The gap at which the waist is gone.
    let breaks: CGFloat
    /// The gap at which both ends are gone.
    let clears: CGFloat
    /// Half the width of each end's foot at the break.
    let nearFoot: CGFloat
    let farFoot: CGFloat
    /// Where along the skin it breaks, from the near face to the far one.
    let breakPoint: CGFloat
  }

  let near: Face
  let far: Face
  let style: Style

  /// A cubic that turns a quarter circle.
  private static let round: CGFloat = 0.5523
  private static let overlap: CGFloat = 4

  func path(gap: CGFloat) -> Path {
    if gap <= 0 { return overlapping(gap) }
    if gap < style.breaks { return joined(gap) }
    return gap < style.clears ? parted(gap) : Path()
  }

  /// 0 until the skin breaks, 1 once both ends are gone.
  func cleared(gap: CGFloat) -> CGFloat {
    min(1, max(0, (gap - style.breaks) / (style.clears - style.breaks)))
  }

  private func overlapping(_ gap: CGFloat) -> Path {
    guard let fillet = fillet(gap) else { return Path() }
    var side = Side(from: inside(near: fillet.near))
    side.addLine(to: fillet.near)
    side.addArc(to: fillet.far, around: fillet.center, radius: style.fillet)
    side.addLine(to: inside(far: fillet.far, gap))
    return side.mirrored
  }

  private func joined(_ gap: CGFloat) -> Path {
    guard let touching = fillet(0) else { return Path() }
    let share = gap / style.breaks
    func blend(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * share }
    let wide = touching.center.x - style.fillet
    let waist = wide * pow(1 - share, 1.7)
    let start = nearFoot(waist + blend(touching.near.x - wide, style.nearFoot))
    let end = farFoot(waist + blend(touching.far.x - wide, style.farFoot), gap)
    let along = (touching.center.y - touching.near.y) / (touching.far.y - touching.near.y)
    let middle = CGPoint(
      x: waist, y: start.point.y + (end.point.y - start.point.y) * blend(along, style.breakPoint))
    var side = Side(from: inside(near: start.point))
    side.addLine(to: start.point)
    side.addCurve(
      to: middle, start.handle(toward: middle),
      CGPoint(x: waist, y: middle.y - (middle.y - start.point.y) * Self.round))
    side.addCurve(
      to: end.point, CGPoint(x: waist, y: middle.y + (end.point.y - middle.y) * Self.round),
      end.handle(toward: middle))
    side.addLine(to: inside(far: end.point, gap))
    return side.mirrored
  }

  private func parted(_ gap: CGFloat) -> Path {
    let left = 1 - cleared(gap: gap)
    let nearLength = style.breaks * style.breakPoint
    let start = nearFoot(style.nearFoot)
    let end = farFoot(style.farFoot, gap)
    var path = tip(at: nearLength * left, on: start, from: inside(near: start.point), left)
    path.addPath(
      tip(at: gap - (style.breaks - nearLength) * left, on: end, from: inside(far: end.point, gap), left))
    return path
  }

  /// One end after the break: a cusp at first, round as it draws back.
  private func tip(at y: CGFloat, on foot: Foot, from inside: CGPoint, _ left: CGFloat) -> Path {
    let sharp = max(0, 1 - (1 - left) * 2.5)
    var side = Side(from: inside)
    side.addLine(to: foot.point)
    side.addCurve(
      to: CGPoint(x: 0, y: y), foot.handle(toward: CGPoint(x: 0, y: y)),
      CGPoint(
        x: foot.point.x * Self.round * (1 - sharp), y: y - (y - foot.point.y) * Self.round * sharp))
    return side.mirrored
  }

  /// The skin reaches into both bodies, so no seam shows where their edges meet it.
  private func inside(near point: CGPoint) -> CGPoint {
    CGPoint(x: point.x, y: min(point.y, -min(near.radius, Self.overlap)))
  }

  private func inside(far point: CGPoint, _ gap: CGFloat) -> CGPoint {
    CGPoint(x: point.x, y: max(point.y, gap + min(far.radius, Self.overlap)))
  }

  private struct Foot {
    let point: CGPoint
    /// Along the outline, toward the middle.
    let inward: CGVector

    func handle(toward other: CGPoint) -> CGPoint {
      let length =
        abs(point.x - other.x) * abs(inward.dx) + abs(point.y - other.y) * abs(inward.dy)
      return CGPoint(
        x: point.x + inward.dx * length * LiquidNeck.round,
        y: point.y + inward.dy * length * LiquidNeck.round)
    }
  }

  private func nearFoot(_ x: CGFloat) -> Foot {
    let (depth, angle) = near.outline(at: x)
    return Foot(point: CGPoint(x: x, y: -depth), inward: CGVector(dx: -cos(angle), dy: sin(angle)))
  }

  private func farFoot(_ x: CGFloat, _ gap: CGFloat) -> Foot {
    let (depth, angle) = far.outline(at: x)
    return Foot(point: CGPoint(x: x, y: gap + depth), inward: CGVector(dx: -cos(angle), dy: -sin(angle)))
  }

  /// The circle that touches both outlines from outside, and where it touches them. nil while one
  /// body hides the other.
  private func fillet(_ gap: CGFloat) -> (center: CGPoint, near: CGPoint, far: CGPoint)? {
    let radius = style.fillet
    let farCenter = CGPoint(x: far.flat, y: gap + far.radius)
    let farReach = far.radius + radius
    func touch(_ center: CGPoint, _ body: CGPoint, _ reach: CGFloat) -> CGPoint {
      CGPoint(
        x: center.x + (body.x - center.x) * radius / reach, y: center.y + (body.y - center.y) * radius / reach
      )
    }
    let rise = farCenter.y - radius
    guard abs(rise) < farReach else { return nil }
    let beside = CGPoint(x: farCenter.x + sqrt(farReach * farReach - rise * rise), y: radius)
    if beside.x <= near.flat {
      return (beside, CGPoint(x: beside.x, y: 0), touch(beside, farCenter, farReach))
    }
    let nearCenter = CGPoint(x: near.flat, y: -near.radius)
    let nearReach = near.radius + radius
    let (dx, dy) = (farCenter.x - nearCenter.x, farCenter.y - nearCenter.y)
    let distance = hypot(dx, dy)
    guard distance > abs(near.radius - far.radius) else { return nil }
    let along = (nearReach * nearReach - farReach * farReach + distance * distance) / (2 * distance)
    let across = sqrt(max(0, nearReach * nearReach - along * along))
    let center = CGPoint(
      x: nearCenter.x + (dx * along + dy * across) / distance,
      y: nearCenter.y + (dy * along - dx * across) / distance)
    return (center, touch(center, nearCenter, nearReach), touch(center, farCenter, farReach))
  }
}

/// One side of the skin. The other is its mirror image, and both make one contour.
private struct Side {
  private let start: CGPoint
  private var curves: [(from: CGPoint, first: CGPoint, second: CGPoint, to: CGPoint)] = []

  init(from start: CGPoint) { self.start = start }

  private var end: CGPoint { curves.last?.to ?? start }

  mutating func addLine(to point: CGPoint) { addCurve(to: point, end, point) }

  mutating func addCurve(to point: CGPoint, _ first: CGPoint, _ second: CGPoint) {
    curves.append((end, first, second, point))
  }

  /// The arc that bulges toward the middle.
  mutating func addArc(to point: CGPoint, around center: CGPoint, radius: CGFloat) {
    let from = atan2(end.y - center.y, end.x - center.x)
    var turn = atan2(point.y - center.y, point.x - center.x) - from
    if turn > 0 { turn -= 2 * .pi }
    let steps = max(1, Int((-turn / (.pi / 2)).rounded(.up)))
    let step = turn / CGFloat(steps)
    let handle = 4 / 3 * tan(step / 4) * radius
    for index in 1...steps {
      let (old, new) = (from + step * CGFloat(index - 1), from + step * CGFloat(index))
      let corner = CGPoint(x: center.x + cos(new) * radius, y: center.y + sin(new) * radius)
      addCurve(
        to: corner, CGPoint(x: end.x - sin(old) * handle, y: end.y + cos(old) * handle),
        CGPoint(x: corner.x + sin(new) * handle, y: corner.y - cos(new) * handle))
    }
  }

  var mirrored: Path {
    func mirror(_ point: CGPoint) -> CGPoint { CGPoint(x: -point.x, y: point.y) }
    var path = Path()
    path.move(to: start)
    for curve in curves { path.addCurve(to: curve.to, control1: curve.first, control2: curve.second) }
    path.addLine(to: mirror(end))
    for curve in curves.reversed() {
      path.addCurve(
        to: mirror(curve.from), control1: mirror(curve.second), control2: mirror(curve.first))
    }
    path.closeSubpath()
    return path
  }
}
