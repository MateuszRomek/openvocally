#if FEATURE_CAPTURE
  import SwiftUI

  /// The capture overlay on one display: the screen dimmed, with the window or area the user
  /// is about to take cut out and ringed. Nothing animates, because the ring follows the pointer
  /// and any easing would trail it.
  public struct CaptureScrim: View {
    let highlight: CGRect?
    @Environment(\.colorSchemeContrast) private var contrast

    /// `highlight` is in the view's own top-left points.
    public init(highlight: CGRect?) {
      self.highlight = highlight
    }

    public var body: some View {
      Canvas { context, size in
        let bounds = CGRect(origin: .zero, size: size)
        let ring = highlight.flatMap { Self.ringRect(around: $0, in: bounds, ringWidth: ringWidth) }
        var dim = Path(bounds)
        if let ring { dim.addPath(Path(ring.insetBy(dx: ringWidth / 2, dy: ringWidth / 2))) }
        context.fill(dim, with: .color(.black.opacity(dimming)), style: FillStyle(eoFill: true))
        guard let ring else { return }
        context.stroke(Path(ring), with: .color(.white), lineWidth: ringWidth)
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }

    /// The path the ring's stroke centers on: just outside `highlight`, but pulled inside
    /// `bounds` on any side where the outside would be clipped by the display edge. The cutout
    /// is this rect inset by half the ring, so it meets the ring's inner edge. Nil when the
    /// highlight is on another display, so this one shows only the dim.
    nonisolated static func ringRect(
      around highlight: CGRect, in bounds: CGRect, ringWidth: CGFloat
    ) -> CGRect? {
      guard highlight.intersects(bounds) else { return nil }
      let outer = highlight.insetBy(dx: -ringWidth / 2, dy: -ringWidth / 2)
      let limit = bounds.insetBy(dx: ringWidth / 2, dy: ringWidth / 2)
      let minX = max(outer.minX, limit.minX)
      let minY = max(outer.minY, limit.minY)
      let maxX = max(min(outer.maxX, limit.maxX), minX)
      let maxY = max(min(outer.maxY, limit.maxY), minY)
      return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private var dimming: Double { contrast == .increased ? 0.5 : 0.3 }
    private var ringWidth: CGFloat { contrast == .increased ? 4 : 3 }
  }
#endif
