import SwiftUI

/// Values copied from OpenVocallyKit CaptureBarStyle, plus the proposed group values.
enum S {
  static let surface = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x18 / 255)
  static let red = Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255)
  static let redText = Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
  static let recordText = Color(red: 1, green: 0x47 / 255, blue: 0x66 / 255)
  static let badgeFill = Color(red: 0x2A / 255, green: 0x2A / 255, blue: 0x2E / 255)
  static let radius: CGFloat = 17  // was 14: concentric with the 12 pt group radius at the 5 pt inset
  static let inset: CGFloat = 5
  static let itemHeight: CGFloat = 32
  static let itemRadius: CGFloat = 8
  static let itemPadding: CGFloat = 10
  static let itemSpacing: CGFloat = 4
  static let hoverFill = 0.06
  static let selectedFill = 0.12
  static let badgeSize: CGFloat = 16
  static let hintGap: CGFloat = 6
  static let hintStrip: CGFloat = hintGap + badgeSize + 8
  static let margin: CGFloat = 24
  // Proposed: option groups.
  static let groupFill = 0.06
  static let groupStroke = 0.08
  static let groupPadding: CGFloat = 4
  static let groupRadius: CGFloat = itemRadius + groupPadding
  static let groupGap: CGFloat = 8
}

enum GroupVariant: String, CaseIterable, Identifiable {
  case a = "A", b = "B"
  var id: String { rawValue }
}

struct GhostLabel<Label: View>: View {
  var selected = false
  @ViewBuilder var label: Label
  @State private var hovering = false
  var body: some View {
    label
      .font(.system(size: 13, weight: .medium))
      .foregroundStyle(selected ? .primary : .secondary)
      .frame(height: S.itemHeight)
      .background(
        RoundedRectangle(cornerRadius: S.itemRadius)
          .fill(.white.opacity(selected ? S.selectedFill : hovering ? S.hoverFill : 0)))
      .contentShape(RoundedRectangle(cornerRadius: S.itemRadius))
      .onHover { hovering = $0 }
  }
}

struct CaptureBarLab: View {
  let variant: GroupVariant
  let hints: Bool
  @State var video = false
  @State var target = "Area"

  var body: some View {
    HStack(spacing: S.groupGap) {
      GhostLabel { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(minWidth: 28) }
        .badge("esc", hints)
      group {
        option("Screenshot", "camera", "S", !video) { video = false }
        option("Video", "video", "V", video) { video = true }
      }
      group {
        ForEach([("Area", "rectangle.dashed", "A"), ("Window", "macwindow", "W"), ("Display", "display", "D")], id: \.0) {
          item in option(item.0, item.1, item.2, target == item.0) { target = item.0 }
        }
      }
      GhostLabel {
        ZStack {
          Text("Record").opacity(video ? 1 : 0)
          Text("Capture").opacity(video ? 0 : 1)
        }
        .foregroundStyle(video ? AnyShapeStyle(S.recordText) : AnyShapeStyle(.primary))
        .padding(.horizontal, S.itemPadding)
      }
      .badge("↩", hints)
    }
    .padding(S.inset)
    .background {
      let shape = RoundedRectangle(cornerRadius: S.radius, style: .continuous)
      shape.fill(S.surface)
        .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1))
        .overlay(shape.stroke(.black.opacity(0.6), lineWidth: 0.5).padding(-0.25))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
        .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
    }
    .environment(\.colorScheme, .dark)
    .fixedSize()
    .padding(S.margin)
    .padding(.bottom, S.hintStrip)
  }

  private func group(@ViewBuilder _ content: () -> some View) -> some View {
    let shape = RoundedRectangle(cornerRadius: S.groupRadius, style: .continuous)
    return HStack(spacing: 0, content: content)
      .padding(S.groupPadding)
      .background(shape.fill(.white.opacity(S.groupFill)))
      .overlay {
        if variant == .b { shape.strokeBorder(.white.opacity(S.groupStroke), lineWidth: 1) }
      }
  }

  private func option(_ title: String, _ icon: String, _ key: String, _ selected: Bool, _ action: @escaping () -> Void)
    -> some View
  {
    GhostLabel(selected: selected) {
      HStack(spacing: S.itemSpacing) {
        Image(systemName: icon).font(.system(size: 15))
        Text(title)
      }
      .padding(.horizontal, S.itemPadding)
    }
    .onTapGesture(perform: action)
    .badge(key, hints)
  }
}

extension View {
  func badge(_ key: String, _ shown: Bool, extra: CGFloat = S.groupPadding) -> some View {
    overlay(alignment: .bottom) {
      let shape = RoundedRectangle(cornerRadius: 4)
      Text(key)
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .padding(.horizontal, 3)
        .frame(minWidth: S.badgeSize, minHeight: S.badgeSize)
        .background(shape.fill(S.badgeFill))
        .overlay(shape.strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .offset(y: S.inset + extra + S.hintGap + S.badgeSize)
        .opacity(shown ? 1 : 0)
    }
  }
}
