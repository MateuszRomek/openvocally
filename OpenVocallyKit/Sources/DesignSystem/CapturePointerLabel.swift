import SwiftUI

/// The capture mode at the pointer: a dark "Screenshot" or a red "Video", the Capture key and the
/// icon of the mode it switches to. A drag adds its size in a chip. Fills one display's overlay;
/// `pointer` is in its top-left points. Never animates: it answers a key and the pointer.
public struct CapturePointerLabel: View {
  let edge: CaptureStyle.Edge
  let keyLabel: String?
  let pointer: CGPoint
  let area: CGSize?
  let tooSmall: Bool
  let increasedContrast: Bool?
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  /// `increasedContrast` overrides the environment, as in `CaptureScrim`.
  public init(
    edge: CaptureStyle.Edge, keyLabel: String?, pointer: CGPoint, area: CGSize? = nil,
    tooSmall: Bool = false, increasedContrast: Bool? = nil
  ) {
    self.edge = edge
    self.keyLabel = keyLabel
    self.pointer = pointer
    self.area = area
    self.tooSmall = tooSmall
    self.increasedContrast = increasedContrast
  }

  private var ic: Bool { increasedContrast ?? (contrast == .increased) }

  public var body: some View {
    let style = CaptureStyle.resolve(edge, increasedContrast: ic, reduceTransparency: reduceTransparency)
    PointerLayout(pointer: pointer) {
      label(style)
      if let area { chip(Self.text(for: area, tooSmall: tooSmall), style) }
    }
    .foregroundStyle(.white)
    .transaction { $0.animation = nil }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func label(_ style: CaptureStyle) -> some View {
    let video = edge == .video
    let shape = RoundedRectangle(cornerRadius: CaptureStyle.labelRadius, style: .continuous)
    return HStack(spacing: CaptureStyle.labelSpacing) {
      icon("camera", or: "video.fill", video)
      ZStack(alignment: .leading) {
        Text("Screenshot").opacity(video ? 0 : 1)
        Text("Video").opacity(video ? 1 : 0)
      }
      HStack(spacing: CaptureStyle.labelSpacing) {
        if let keyLabel { Text(keyLabel) }
        icon("video", or: "camera", video)
      }
      .opacity(CaptureStyle.labelHint(increasedContrast: ic))
    }
    .textStyle(.body).fontWeight(.medium)
    .lineLimit(1)
    .fixedSize()
    .padding(.horizontal, CaptureStyle.labelPadding)
    .frame(height: CaptureStyle.labelHeight)
    .background(video ? .token(.recording) : Color.black.opacity(style.chipFill), in: shape)
    .overlay { border(shape, style) }
  }

  /// Both symbols keep their place, so the label is as wide in either mode.
  private func icon(_ screenshot: String, or video: String, _ isVideo: Bool) -> some View {
    ZStack {
      Image(systemName: screenshot).opacity(isVideo ? 0 : 1)
      Image(systemName: video).opacity(isVideo ? 1 : 0)
    }
  }

  private func chip(_ text: String, _ style: CaptureStyle) -> some View {
    Text(text)
      .textStyle(.caption).fontWeight(.medium).monospacedDigit()
      .fixedSize()
      .padding(.horizontal, CaptureStyle.chipPadding)
      .frame(height: CaptureStyle.chipHeight)
      .background(.black.opacity(style.chipFill), in: Capsule())
      .overlay { border(Capsule(), style) }
  }

  @ViewBuilder private func border(_ shape: some InsettableShape, _ style: CaptureStyle) -> some View {
    if style.chipBorderWidth > 0 {
      shape.strokeBorder(.white.opacity(style.chipBorderOpacity), lineWidth: style.chipBorderWidth)
    }
  }

  static func text(for area: CGSize, tooSmall: Bool) -> String {
    tooSmall ? "Too small" : "\(Int(area.width.rounded()))×\(Int(area.height.rounded()))"
  }

  /// Below and right of the pointer, or on the other side when the display's edge would clip
  /// it. The chip's room counts even without a chip, so a drag's start never moves the label.
  nonisolated static func frames(label: CGSize, chip: CGSize, at pointer: CGPoint, in bounds: CGSize)
    -> (label: CGRect, chip: CGRect)
  {
    let offset = CaptureStyle.labelOffset
    let gap = CaptureStyle.chipGap
    let left = pointer.x + offset.width + max(label.width, chip.width) > bounds.width
    let above =
      pointer.y + offset.height + label.height + gap + CaptureStyle.chipHeight > bounds.height
    func x(_ width: CGFloat) -> CGFloat {
      max(0, left ? pointer.x - offset.width - width : pointer.x + offset.width)
    }
    let y = above ? pointer.y - offset.height - label.height : pointer.y + offset.height
    return (
      CGRect(origin: CGPoint(x: x(label.width), y: y), size: label),
      CGRect(
        origin: CGPoint(x: x(chip.width), y: above ? y - gap - chip.height : y + label.height + gap),
        size: chip)
    )
  }
}

private struct PointerLayout: Layout {
  let pointer: CGPoint

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard let label = subviews.first else { return }
    let chip = subviews.dropFirst().first
    let frames = CapturePointerLabel.frames(
      label: label.sizeThatFits(.unspecified), chip: chip?.sizeThatFits(.unspecified) ?? .zero,
      at: pointer, in: bounds.size)
    func place(_ view: LayoutSubview?, _ frame: CGRect) {
      let origin = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
      view?.place(at: origin, proposal: ProposedViewSize(frame.size))
    }
    place(label, frames.label)
    place(chip, frames.chip)
  }
}
