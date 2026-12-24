import CoreGraphics
import DesignSystem

/// Where the pill starts and rests on one display. Every y is a distance down from the screen's
/// top edge.
struct PillPlacement: Equatable, Sendable {
  enum Housing: Sendable {
    case notch
    /// Black and free-standing, so the pill starts behind it, whole.
    case island
    case none
  }

  let housing: Housing
  /// The pill's centre, in global screen points.
  let midX: CGFloat
  /// The line the pill flows out of.
  let origin: CGFloat
  let housingWidth: CGFloat
  let hiddenTop: CGFloat
  let restingTop: CGFloat

  /// `fallbackMenuBarHeight` stands in for a menu bar that leaves no gap above the visible
  /// frame, such as an auto-hidden one.
  init(_ screen: ScreenGeometry, fallbackMenuBarHeight: CGFloat) {
    if let notch = NotchGeometry(screen) {
      housing = notch.size.width < OverlayMetrics.islandMaxWidth ? .island : .notch
      midX = notch.midX
      origin = notch.size.height
      housingWidth = notch.size.width
      restingTop = notch.size.height + OverlayMetrics.pillGap
    } else {
      housing = .none
      midX = screen.frame.midX
      origin = 0
      housingWidth = 0
      restingTop = screen.menuBarHeight(fallback: fallbackMenuBarHeight) + OverlayMetrics.pillGap
    }
    let depth: CGFloat = housing == .island ? 1 : 2
    hiddenTop = origin - OverlayMetrics.pillHeight - depth
  }

  /// The canvas pinned to the screen's top edge, centered on the pill.
  func panelFrame(on screen: CGRect) -> CGRect {
    let size = OverlayMetrics.pillCanvas
    return CGRect(
      x: midX - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height)
  }

  var enter: Motion { housing == .none ? .pillEnterFar : .pillEnter }
  var exit: Motion { housing == .none ? .pillExitFar : .pillExit }

  var clipTop: CGFloat { housing == .island ? 0 : origin }

  /// How far a pill has emerged when its top edge is on `origin`. Any less and the housing cuts it.
  var clear: CGFloat { (origin - hiddenTop) / (restingTop - hiddenTop) }

  /// The pill's top edge. A spring that swings past hidden stays at hidden.
  func top(emerged: CGFloat) -> CGFloat {
    hiddenTop + (restingTop - hiddenTop) * max(0, emerged)
  }

  /// How wide a pill of `width` draws while it is `emerged`. Beside an island nothing hides the
  /// pill's sides, so until the pill is clear of the island it is never wider than the island.
  func width(_ width: CGFloat, emerged: CGFloat) -> CGFloat {
    guard housing == .island else { return width }
    let start = OverlayMetrics.pillHeight
    let covered = min(1, max(0, emerged) / clear)
    let freed = min(1, max(0, (emerged - clear) / (1 - clear)))
    let limit = start + (housingWidth - start) * covered + max(0, width - housingWidth) * freed
    return min(width, limit)
  }

  /// The part of a pill that shows, with `x` from the pill's centre. `width` is the width at rest
  /// and `emerged` runs from 0, hidden, to 1, at rest. nil draws nothing, as hidden does on every
  /// display.
  func visiblePill(width: CGFloat, emerged: CGFloat) -> CGRect? {
    guard emerged > 0 else { return nil }
    let top = top(emerged: emerged)
    let bottom = top + OverlayMetrics.pillHeight
    guard bottom > clipTop else { return nil }
    let visibleTop = max(top, clipTop)
    let width = self.width(width, emerged: emerged)
    return CGRect(x: -width / 2, y: visibleTop, width: width, height: bottom - visibleTop)
  }
}
