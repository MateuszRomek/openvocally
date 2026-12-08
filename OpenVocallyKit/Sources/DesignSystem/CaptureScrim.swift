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
        var dim = Path(CGRect(origin: .zero, size: size))
        if let highlight { dim.addPath(Path(highlight)) }
        context.fill(dim, with: .color(.black.opacity(dimming)), style: FillStyle(eoFill: true))
        guard let highlight else { return }
        let ring = Path(highlight.insetBy(dx: -ringWidth / 2, dy: -ringWidth / 2))
        context.stroke(ring, with: .color(.white), lineWidth: ringWidth)
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }

    private var dimming: Double { contrast == .increased ? 0.5 : 0.3 }
    private var ringWidth: CGFloat { contrast == .increased ? 4 : 3 }
  }
#endif
