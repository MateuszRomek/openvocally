#if FEATURE_CAPTURE
  import SwiftUI

  /// The capture overlay on one display: the screen dimmed, with the window or area the user
  /// is about to take cut out and ringed. The ring never animates, because it follows the
  /// pointer and any easing would trail it. A pick flashes its region white once.
  public struct CaptureScrim: View {
    let highlight: CGRect?
    let flash: CGRect?
    let flashes: Int
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Rects are in the view's own top-left points. Each change of `flashes` flashes `flash`.
    public init(highlight: CGRect?, flash: CGRect? = nil, flashes: Int = 0) {
      self.highlight = highlight
      self.flash = flash
      self.flashes = flashes
    }

    public var body: some View {
      ZStack {
        scrim
        flashLayer
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }

    /// Starts at its peak and fades out over `flashFade`. Under Reduce Motion it holds still
    /// for the shorter `flashHoldReduced` and goes without a fade.
    private var flashLayer: some View {
      Canvas { context, size in
        guard let flash else { return }
        let region = flash.intersection(CGRect(origin: .zero, size: size))
        guard !region.isNull else { return }
        context.fill(Path(region), with: .color(.white))
      }
      .keyframeAnimator(initialValue: 0.0, trigger: flashes) { content, opacity in
        content.opacity(opacity)
      } keyframes: { _ in
        MoveKeyframe(flashPeak)
        LinearKeyframe(flashPeak, duration: reduceMotion ? Self.flashHoldReduced : 0)
        CubicKeyframe(0, duration: reduceMotion ? 0 : Self.flashFade)
      }
    }

    private var scrim: some View {
      Canvas { context, size in
        let bounds = CGRect(origin: .zero, size: size)
        let ring = highlight.flatMap { Self.ringRect(around: $0, in: bounds, ringWidth: ringWidth) }
        var dim = Path(bounds)
        if let ring { dim.addPath(Path(ring.insetBy(dx: ringWidth / 2, dy: ringWidth / 2))) }
        context.fill(dim, with: .color(.black.opacity(dimming)), style: FillStyle(eoFill: true))
        guard let ring else { return }
        context.stroke(Path(ring), with: .color(.white), lineWidth: ringWidth)
      }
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
    private var flashPeak: Double { contrast == .increased ? 0.6 : 0.4 }
    /// About 150 ms from the click to the plain ring.
    static let flashFade: TimeInterval = 0.15
    static let flashHoldReduced: TimeInterval = 0.1
  }
#endif
