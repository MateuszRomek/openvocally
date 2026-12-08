#if FEATURE_CAPTURE
  import AppKit

  /// The notch's top edge and shape on the display that shows it, in global screen points, so a
  /// panel can sit under the notch the user sees.
  public struct NotchAnchor: Equatable, Sendable {
    public let top: CGFloat
    public let notch: NotchGeometry

    init(top: CGFloat, notch: NotchGeometry) {
      self.top = top
      self.notch = notch
    }

    /// The anchor the notch would have on `screen`, for a panel shown while the notch is hidden.
    @MainActor public init(_ screen: NSScreen, fallbackMenuBarHeight: CGFloat) {
      self.init(
        top: screen.frame.maxY,
        notch: NotchPlacement(screen, fallbackMenuBarHeight: fallbackMenuBarHeight).notch)
    }

    /// A rectangle of `size` centered under the notch, `gap` below it.
    public func frame(below size: CGSize, gap: CGFloat) -> CGRect {
      CGRect(
        x: notch.midX - size.width / 2, y: top - notch.size.height - gap - size.height,
        width: size.width, height: size.height)
    }
  }
#endif
