#if FEATURE_CAPTURE
  import SwiftUI

  /// What the overlay rings on one display, in the view's own top-left points.
  public struct CaptureHighlight: Equatable, Sendable {
    public enum Kind: Sendable, Equatable { case window, area, display }

    public var rect: CGRect
    public var kind: Kind
    /// The chip beside the target; nil draws none.
    public var chip: String?
    /// An area under the smallest pick: the edge draws at half opacity.
    public var tooSmall: Bool
    /// The corner an area is dragged by: its chip sits there instead of below the area.
    public var anchor: CGPoint?

    public init(
      rect: CGRect, kind: Kind, chip: String? = nil, tooSmall: Bool = false, anchor: CGPoint? = nil
    ) {
      self.rect = rect
      self.kind = kind
      self.chip = chip
      self.tooSmall = tooSmall
      self.anchor = anchor
    }

    var radius: CGFloat { kind == .window ? CaptureStyle.windowRadius : 0 }
  }

  /// The chip at the top of the display under the pointer that names the mode.
  public struct CaptureModeChip: Equatable, Sendable {
    public var edge: CaptureStyle.Edge
    /// The mode the next press switches to, or nil when the next press hides the overlay.
    public var next: String?
    /// The Capture key's label, such as "⌥S", or nil when no key is bound.
    public var key: String?

    public init(edge: CaptureStyle.Edge, next: String?, key: String? = nil) {
      self.edge = edge
      self.next = next
      self.key = key
    }

    /// `⌥S Video` with a key bound, `Next: Video` without one.
    public var hint: String? {
      guard let next else { return nil }
      return key.map { "\($0) \(next)" } ?? "Next: \(next)"
    }
  }

  /// The capture overlay on one display: the screen dimmed, with the target cut out and ringed
  /// by an edge and a hairline, a chip beside it, and the mode chip. Geometry, chips and the
  /// mode never animate: they follow the pointer or a key, so they snap per event. A pick flashes
  /// its region once.
  public struct CaptureScrim: View {
    let highlight: CaptureHighlight?
    let edge: CaptureStyle.Edge
    let dimmed: Bool
    let modeChip: CaptureModeChip?
    let insets: EdgeInsets
    let recording: CaptureHighlight?
    let flash: CaptureHighlight?
    let flashes: Int
    /// Holds the flash as Reduce Motion does, for the gallery.
    let forcesReduceMotion: Bool
    /// Overrides the environment's contrast: the gallery's columns and the overlay's panels,
    /// whose hosting views do not see the system setting.
    var increasedContrast: Bool?
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// `insets` are the menu bar and Dock areas, for the mode and display chips. Each change of
    /// `flashes` flashes `flash`. `recording` keeps a video's red edge while the overlay is up.
    public init(
      highlight: CaptureHighlight?, edge: CaptureStyle.Edge = .screenshot, dimmed: Bool = true,
      modeChip: CaptureModeChip? = nil, insets: EdgeInsets = EdgeInsets(),
      recording: CaptureHighlight? = nil, flash: CaptureHighlight? = nil, flashes: Int = 0,
      forcesReduceMotion: Bool = false, increasedContrast: Bool? = nil
    ) {
      self.forcesReduceMotion = forcesReduceMotion
      self.increasedContrast = increasedContrast
      self.recording = recording
      self.highlight = highlight
      self.edge = edge
      self.dimmed = dimmed
      self.modeChip = modeChip
      self.insets = insets
      self.flash = flash
      self.flashes = flashes
    }

    /// The same scrim with its contrast overridden.
    public func increasedContrast(_ on: Bool?) -> CaptureScrim {
      var copy = self
      copy.increasedContrast = on
      return copy
    }

    private var style: CaptureStyle {
      .resolve(
        edge, increasedContrast: increasedContrast ?? (contrast == .increased),
        reduceTransparency: reduceTransparency)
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
      Canvas { context, size in
        guard let flash else { return }
        context.clip(to: Path(CGRect(origin: .zero, size: size)))
        context.fill(
          Path(roundedRect: flash.rect, cornerRadius: flash.radius, style: .continuous), with: .color(.white))
      }
      .keyframeAnimator(initialValue: 0.0, trigger: flashes) { content, opacity in
        content.opacity(opacity)
      } keyframes: { _ in
        MoveKeyframe(style.flashPeak)
        LinearKeyframe(
          style.flashPeak, duration: reduceMotion || forcesReduceMotion ? CaptureStyle.flashHoldReduced : 0)
        LinearKeyframe(
          0, duration: reduceMotion || forcesReduceMotion ? 0 : CaptureStyle.flashFade,
          timingCurve: .bezier(
            startControlPoint: UnitPoint(x: 0.23, y: 1), endControlPoint: UnitPoint(x: 0.32, y: 1)))
      }
    }

    private var scrim: some View {
      Canvas { context, size in
        let style = style
        let bounds = CGRect(origin: .zero, size: size)
        let ring = highlight.flatMap {
          Self.ringRect(around: $0.rect, in: bounds, ringWidth: style.edgeWidth, margin: style.hairlineWidth)
        }
        let radius = highlight?.radius ?? 0
        if dimmed {
          var dim = Path(bounds)
          if let ring {
            let cut = ring.insetBy(dx: style.edgeWidth / 2, dy: style.edgeWidth / 2)
            dim.addPath(Path(roundedRect: cut, cornerRadius: radius, style: .continuous))
          }
          context.fill(dim, with: .color(.black.opacity(style.dim)), style: FillStyle(eoFill: true))
        }
        if let recording,
          let ring = Self.ringRect(
            around: recording.rect, in: bounds, ringWidth: style.edgeWidth, margin: style.hairlineWidth)
        {
          context.stroke(
            Path(roundedRect: ring, cornerRadius: recording.radius + style.edgeWidth / 2, style: .continuous),
            with: .color(Color(nsColor: .systemRed)), lineWidth: style.edgeWidth)
        }
        if let ring, let highlight {
          let factor = highlight.tooSmall ? CaptureStyle.tooSmallEdgeFactor : 1
          let out = style.edgeWidth / 2 + style.hairlineWidth / 2
          let hairline = ring.insetBy(dx: -out, dy: -out)
          context.stroke(
            Path(roundedRect: hairline, cornerRadius: radius + out + style.edgeWidth / 2, style: .continuous),
            with: .color(.black.opacity(style.hairlineOpacity * factor)), lineWidth: style.hairlineWidth)
          let color: Color = style.edge == .video ? Color(nsColor: .systemRed) : .white
          context.stroke(
            Path(roundedRect: ring, cornerRadius: radius + style.edgeWidth / 2, style: .continuous),
            with: .color(color.opacity(style.edgeOpacity * factor)), lineWidth: style.edgeWidth)
          if let chip = highlight.chip {
            let text = context.resolve(chipText(Text(chip)))
            let chipSize = Self.chipSize(text.measure(in: bounds.size))
            let origin =
              highlight.kind == .display
              ? Self.displayChipOrigin(chipSize, in: bounds, bottomInset: insets.bottom)
              : highlight.anchor.map { Self.chipOrigin(chipSize, at: $0, of: ring, in: bounds) }
                ?? Self.chipOrigin(chipSize, beside: ring, in: bounds)
            drawChip(text, in: CGRect(origin: origin, size: chipSize), style: style, context: &context)
          }
        }
        if let modeChip {
          let text = context.resolve(chipText(modeText(modeChip)))
          let chipSize = Self.chipSize(text.measure(in: bounds.size))
          let origin = CGPoint(x: bounds.midX - chipSize.width / 2, y: insets.top + CaptureStyle.chipInset)
          drawChip(text, in: CGRect(origin: origin, size: chipSize), style: style, context: &context)
        }
      }
    }

    private func chipText(_ text: Text) -> Text {
      text.font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.white)
    }

    private func modeText(_ chip: CaptureModeChip) -> Text {
      let name = chip.edge == .video ? "Video" : "Screenshot"
      let dot = chip.edge == .video ? Text("● ").foregroundStyle(Color(nsColor: .systemRed)) : Text("")
      guard let hint = chip.hint else { return Text("\(dot)\(name)") }
      let hintText = Text(hint).foregroundStyle(.white.opacity(CaptureStyle.chipHintOpacity))
      return Text("\(dot)\(name)  \(hintText)")
    }

    private func drawChip(
      _ text: GraphicsContext.ResolvedText, in rect: CGRect, style: CaptureStyle,
      context: inout GraphicsContext
    ) {
      let capsule = Capsule().path(in: rect)
      context.fill(capsule, with: .color(.black.opacity(style.chipFill)))
      if style.chipBorderWidth > 0 {
        context.stroke(
          capsule, with: .color(.white.opacity(style.chipBorderOpacity)), lineWidth: style.chipBorderWidth)
      }
      context.draw(text, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
    }

    nonisolated static func chipSize(_ text: CGSize) -> CGSize {
      CGSize(width: ceil(text.width) + 2 * CaptureStyle.chipPadding, height: CaptureStyle.chipHeight)
    }

    /// Centred `chipOffset` below the target; above it when the display's bottom edge would clip
    /// it; inside the target's bottom when both would. Always kept inside the display.
    nonisolated static func chipOrigin(_ chip: CGSize, beside target: CGRect, in bounds: CGRect) -> CGPoint {
      let gap = CaptureStyle.chipOffset
      var y = target.maxY + gap
      if y + chip.height > bounds.maxY { y = target.minY - gap - chip.height }
      if y < bounds.minY { y = min(target.maxY, bounds.maxY) - gap - chip.height }
      let x = min(max(target.midX - chip.width / 2, bounds.minX + gap), bounds.maxX - gap - chip.width)
      return CGPoint(x: x, y: max(y, bounds.minY))
    }

    /// `chipOffset` outside the dragged corner `anchor` of `area`, away from the area; flipped
    /// to the inside on a side where the display would clip it.
    nonisolated static func chipOrigin(
      _ chip: CGSize, at anchor: CGPoint, of area: CGRect, in bounds: CGRect
    ) -> CGPoint {
      let gap = CaptureStyle.chipOffset
      let right = anchor.x >= area.midX
      let below = anchor.y >= area.midY
      var x = right ? anchor.x + gap : anchor.x - gap - chip.width
      var y = below ? anchor.y + gap : anchor.y - gap - chip.height
      if x < bounds.minX || x + chip.width > bounds.maxX {
        x = right ? anchor.x - gap - chip.width : anchor.x + gap
      }
      if y < bounds.minY || y + chip.height > bounds.maxY {
        y = below ? anchor.y - gap - chip.height : anchor.y + gap
      }
      return CGPoint(
        x: min(max(x, bounds.minX), bounds.maxX - chip.width),
        y: min(max(y, bounds.minY), bounds.maxY - chip.height))
    }

    /// Bottom-centre of the display, `chipInset` above the Dock area.
    nonisolated static func displayChipOrigin(_ chip: CGSize, in bounds: CGRect, bottomInset: CGFloat)
      -> CGPoint
    {
      CGPoint(
        x: bounds.midX - chip.width / 2, y: bounds.maxY - bottomInset - CaptureStyle.chipInset - chip.height)
    }

    /// The path the edge's stroke centers on: just outside `highlight`, but pulled inside
    /// `bounds` on any side where the outside would be clipped by the display edge. The cutout
    /// is this rect inset by half the edge, so it meets the edge's inner side. A pulled-in side
    /// keeps `margin` (the hairline) between the edge and the bezel. Nil when the highlight is on
    /// another display, so this one shows only the dim.
    nonisolated static func ringRect(
      around highlight: CGRect, in bounds: CGRect, ringWidth: CGFloat, margin: CGFloat = 0
    ) -> CGRect? {
      guard highlight.intersects(bounds) else { return nil }
      let outer = highlight.insetBy(dx: -ringWidth / 2, dy: -ringWidth / 2)
      let limit = bounds.insetBy(dx: ringWidth / 2 + margin, dy: ringWidth / 2 + margin)
      let minX = max(outer.minX, limit.minX)
      let minY = max(outer.minY, limit.minY)
      let maxX = max(min(outer.maxX, limit.maxX), minX)
      let maxY = max(min(outer.maxY, limit.maxY), minY)
      return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
  }
#endif
