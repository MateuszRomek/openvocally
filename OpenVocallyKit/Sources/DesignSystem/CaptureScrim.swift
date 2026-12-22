import SwiftUI

/// The capture overlay on one display, in the view's own top-left points: the screen dimmed,
/// with the dragged area cut out and ringed by an edge and a hairline. The area never animates:
/// it follows the pointer. A pick flashes once.
public struct CaptureScrim: View {
  let area: CGRect?
  let tooSmall: Bool
  let mode: CaptureStyle.Mode
  let dimmed: Bool
  let flash: CGRect?
  let forcesReduceMotion: Bool
  let increasedContrast: Bool?
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// `tooSmall` draws the edge of an area that a release would not take at half opacity. Setting
  /// `flash` flashes that region. `forcesReduceMotion` and `increasedContrast` override the
  /// environment, for the gallery and for hosting views that do not see the system setting.
  public init(
    area: CGRect?, tooSmall: Bool = false, mode: CaptureStyle.Mode = .screenshot, dimmed: Bool = true,
    flash: CGRect? = nil, forcesReduceMotion: Bool = false, increasedContrast: Bool? = nil
  ) {
    self.area = area
    self.tooSmall = tooSmall
    self.mode = mode
    self.dimmed = dimmed
    self.flash = flash
    self.forcesReduceMotion = forcesReduceMotion
    self.increasedContrast = increasedContrast
  }

  private var style: CaptureStyle {
    .resolve(mode, increasedContrast: increasedContrast ?? (contrast == .increased))
  }

  public var body: some View {
    ZStack {
      scrim
      flashLayer
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// Starts at its peak and eases out over `flashFade`. Under Reduce Motion it holds for
  /// `flashHoldReduced` and goes without a fade.
  private var flashLayer: some View {
    Canvas { context, _ in
      if let flash { context.fill(Path(flash), with: .color(.white)) }
    }
    .keyframeAnimator(initialValue: 0.0, trigger: flash) { content, opacity in
      content.opacity(opacity)
    } keyframes: { _ in
      MoveKeyframe(style.flashPeak)
      LinearKeyframe(
        style.flashPeak, duration: reduceMotion || forcesReduceMotion ? CaptureStyle.flashHoldReduced : 0)
      LinearKeyframe(
        0, duration: reduceMotion || forcesReduceMotion ? 0 : CaptureStyle.flashFade,
        timingCurve: CaptureStyle.flashCurve)
    }
  }

  private var scrim: some View {
    Canvas { context, size in
      let style = style
      let bounds = CGRect(origin: .zero, size: size)
      let ring = area.flatMap {
        Self.ringRect(around: $0, in: bounds, ringWidth: style.edgeWidth, margin: style.hairlineWidth)
      }
      if dimmed {
        var dim = Path(bounds)
        if let ring { dim.addRect(ring.insetBy(dx: style.edgeWidth / 2, dy: style.edgeWidth / 2)) }
        context.fill(dim, with: .color(.black.opacity(style.dim)), style: FillStyle(eoFill: true))
      }
      guard let ring else { return }
      let factor = tooSmall ? CaptureStyle.tooSmallEdgeFactor : 1
      let out = style.edgeWidth / 2 + style.hairlineWidth / 2
      context.stroke(
        Path(roundedRect: ring.insetBy(dx: -out, dy: -out), cornerRadius: out + style.edgeWidth / 2),
        with: .color(.black.opacity(style.hairlineOpacity * factor)), lineWidth: style.hairlineWidth)
      let color: Color = style.mode == .video ? .token(.recording) : .white
      context.stroke(
        Path(roundedRect: ring, cornerRadius: style.edgeWidth / 2),
        with: .color(color.opacity(style.edgeOpacity * factor)), lineWidth: style.edgeWidth)
    }
  }

  /// The path the edge's stroke centers on: just outside `area`, but pulled inside
  /// `bounds` on any side where the outside would be clipped by the display edge. The cutout
  /// is this rect inset by half the edge, so it meets the edge's inner side. A pulled-in side
  /// keeps `margin` (the hairline) between the edge and the bezel. Nil when the area is on
  /// another display, so this one shows only the dim.
  nonisolated static func ringRect(
    around area: CGRect, in bounds: CGRect, ringWidth: CGFloat, margin: CGFloat = 0
  ) -> CGRect? {
    guard area.intersects(bounds) else { return nil }
    let outer = area.insetBy(dx: -ringWidth / 2, dy: -ringWidth / 2)
    let limit = bounds.insetBy(dx: ringWidth / 2 + margin, dy: ringWidth / 2 + margin)
    let minX = max(outer.minX, limit.minX)
    let minY = max(outer.minY, limit.minY)
    let maxX = max(min(outer.maxX, limit.maxX), minX)
    let maxY = max(min(outer.maxY, limit.maxY), minY)
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
  }
}
