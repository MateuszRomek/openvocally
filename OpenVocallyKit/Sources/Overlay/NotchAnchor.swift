import AppKit

/// Where the pill rests on the display that shows it, in global screen points, so a panel can sit
/// under it.
public struct NotchAnchor: Equatable, Sendable {
  let midX: CGFloat
  let bottom: CGFloat

  /// `top` is the screen's top edge.
  init(under placement: PillPlacement, top: CGFloat) {
    midX = placement.midX
    bottom = top - placement.restingTop - OverlayMetrics.pillHeight
  }

  /// The anchor the pill would have on `screen`, for a panel shown while the pill is hidden.
  @MainActor init(_ screen: NSScreen, fallbackMenuBarHeight: CGFloat) {
    self.init(
      under: PillPlacement(ScreenGeometry(screen), fallbackMenuBarHeight: fallbackMenuBarHeight),
      top: screen.frame.maxY)
  }

  /// A rectangle of `size` centered under the pill, `gap` below it.
  func frame(below size: CGSize, gap: CGFloat) -> CGRect {
    CGRect(x: midX - size.width / 2, y: bottom - gap - size.height, width: size.width, height: size.height)
  }
}
