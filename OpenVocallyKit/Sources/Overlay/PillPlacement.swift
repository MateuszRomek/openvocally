import CoreGraphics

/// Where the pill starts and rests on one display. Every y is a distance down from the screen's
/// top edge.
struct PillPlacement: Equatable, Sendable {
  enum Housing: Sendable {
    /// The pill starts above the notch's lower edge, which cuts it.
    case notch
    /// Black and free-standing, so the pill starts behind it, whole.
    case island
    /// The pill starts above the screen's top edge.
    case none
  }

  let housing: Housing
  /// The pill's centre, in global screen points.
  let midX: CGFloat
  /// The line the pill flows out of.
  let origin: CGFloat
  let hiddenTop: CGFloat
  let restingTop: CGFloat

  /// `fallbackMenuBarHeight` stands in for a menu bar that leaves no gap above the visible
  /// frame, such as an auto-hidden one.
  init(_ screen: ScreenGeometry, fallbackMenuBarHeight: CGFloat) {
    if let notch = NotchGeometry(screen) {
      housing = notch.size.width < OverlayMetrics.islandMaxWidth ? .island : .notch
      midX = notch.midX
      origin = notch.size.height
      restingTop = notch.size.height + OverlayMetrics.pillGap
    } else {
      housing = .none
      midX = screen.frame.midX
      origin = 0
      restingTop = screen.menuBarHeight(fallback: fallbackMenuBarHeight) + OverlayMetrics.pillGap
    }
    let depth: CGFloat = housing == .island ? 1 : 2
    hiddenTop = origin - OverlayMetrics.pillHeight - depth
  }

  var clipTop: CGFloat { housing == .island ? 0 : origin }

  /// The part of a pill `width` wide that shows, with `x` from the pill's centre. `emerged` runs
  /// from 0, hidden, to 1, at rest. nil draws nothing, as hidden does on every display.
  func visiblePill(width: CGFloat, emerged: CGFloat) -> CGRect? {
    guard emerged > 0 else { return nil }
    let top = hiddenTop + (restingTop - hiddenTop) * emerged
    let bottom = top + OverlayMetrics.pillHeight
    guard bottom > clipTop else { return nil }
    let visibleTop = max(top, clipTop)
    return CGRect(x: -width / 2, y: visibleTop, width: width, height: bottom - visibleTop)
  }
}
