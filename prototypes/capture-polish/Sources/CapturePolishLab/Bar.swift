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
  static let groupPadding: CGFloat = 4
  static let groupRadius: CGFloat = itemRadius + groupPadding
  static let groupGap: CGFloat = 8
}

enum GroupVariant: String, CaseIterable, Identifiable {
  /// Solid bar, filled option groups, per-item hover fill (round 1).
  case a = "A"
  /// Liquid Glass bar, groups split by spacing, one sliding lozenge per group, no hover fill.
  case c = "C"
  /// As C, but the lozenge is itself interactive glass morphing inside a GlassEffectContainer.
  case d = "D"
  /// As C, on glass tinted black at 35 % so the bar reads the same on a light backdrop.
  case e35 = "E35"
  /// As E35 at 50 %.
  case e50 = "E50"
  /// As E50, plus a 50 % black fill under the glass, since the tint alone barely darkens it.
  case e50u = "E50U"
  /// E50U with dividers between the four groups and explicit white label opacities (round 4).
  case f = "F"
  var id: String { rawValue }
  var isGlass: Bool { self != .a }
  /// C's layout: groups split by spacing with one sliding white lozenge.
  var slidesLozenge: Bool { self == .c || self == .e35 || self == .e50 || self == .e50u || self == .f }
  var underlay: Bool { self == .e50u || self == .f }
  var glassTint: Double {
    switch self {
    case .e35: 0.35
    case .e50, .e50u, .f: 0.5
    default: 0
    }
  }
}

/// Variant F's tunables. Increase Contrast and Reduce Transparency are simulated in the lab
/// and OR-ed with the system settings.
struct Tune: Equatable {
  var increaseContrast = false
  var reduceTransparency = false
  var divider = 0.40
  var dividerIC = 0.55
  var unselected = 0.62
  var unselectedIC = 0.80
  static let selected = 1.0
  static let hover = 0.88
  static let disabled = 0.30
  static let lozengeIC = 0.24
  static let outlineIC = 0.30
  static let dividerHeight: CGFloat = 20
  static let dividerSpace: CGFloat = 10

  var dividerOpacity: Double { increaseContrast ? max(dividerIC, divider) : divider }
  var unselectedOpacity: Double { increaseContrast ? max(unselectedIC, unselected) : unselected }
  var lozenge: Double { increaseContrast ? Tune.lozengeIC : G.lozengeFill }
}

/// Values for the glass variants C and D.
enum G {
  static let radius: CGFloat = 13  // concentric with the 8 pt lozenge at the 5 pt inset
  static let groupGap: CGFloat = 16
  static let itemGap: CGFloat = 2
  static let lozengeFill = 0.15
  /// Motion.hoverExpand.
  static let slide = Animation.spring(response: 0.3, dampingFraction: 1)
}

/// The macOS 26 control surface from DesignSystem/Surface.swift: Liquid Glass, or the regular
/// material before 26 and under Reduce Transparency.
struct ControlSurface<Sh: Shape>: ViewModifier {
  let shape: Sh
  var tint = 0.0
  var underlay = false
  var simulateReduceTransparency = false
  @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
  func body(content: Content) -> some View {
    let reduceTransparency = systemReduceTransparency || simulateReduceTransparency
    if #available(macOS 26, *), !reduceTransparency {
      content
        .background(.black.opacity(underlay ? tint : 0), in: shape)
        .glassEffect(tint > 0 ? .regular.tint(.black.opacity(tint)) : .regular, in: shape)
    } else if reduceTransparency {
      content.background(S.surface, in: shape)
    } else {
      content.background(.regularMaterial, in: shape)
    }
  }
}

struct GhostLabel<Label: View>: View {
  var selected = false
  var fills = true
  var forceHover = false
  /// F: explicit white opacities instead of the vibrant .secondary.
  var tune: Tune? = nil
  var disabled = false
  @ViewBuilder var label: Label
  @State private var hovering = false
  var body: some View {
    let hot = hovering || forceHover
    label
      .font(.system(size: 13, weight: .medium))
      .foregroundStyle(style(hot: hot))
      .frame(height: S.itemHeight)
      .background(
        RoundedRectangle(cornerRadius: S.itemRadius)
          .fill(.white.opacity(!fills ? 0 : selected ? S.selectedFill : hot ? S.hoverFill : 0)))
      .contentShape(RoundedRectangle(cornerRadius: S.itemRadius))
      .onHover { hovering = $0 }
  }

  private func style(hot: Bool) -> AnyShapeStyle {
    guard let tune else {
      return selected || (!fills && hot) ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
    }
    let opacity =
      disabled ? Tune.disabled : selected ? Tune.selected : hot ? Tune.hover : tune.unselectedOpacity
    return AnyShapeStyle(Color.white.opacity(opacity))
  }
}

struct CaptureBarLab: View {
  let variant: GroupVariant
  let hints: Bool
  var hovered: String? = nil
  var tune = Tune()
  @State var video = false
  @State var target = "Area"
  @Namespace private var ns
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: variant == .f ? 0 : variant.isGlass ? G.groupGap : S.groupGap) {
      GhostLabel(fills: !variant.isGlass, tune: ftune) {
        Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(minWidth: 28)
      }
      .badge("esc", hints, extra: extra)
      divider
      group {
        option("Screenshot", "camera", "S", !video, lozenge: "mode") { video = false }
        option("Video", "video", "V", video, lozenge: "mode") { video = true }
      }
      divider
      group {
        ForEach([("Area", "rectangle.dashed", "A"), ("Window", "macwindow", "W"), ("Display", "display", "D")], id: \.0) {
          item in option(item.0, item.1, item.2, target == item.0, lozenge: "target") { target = item.0 }
        }
      }
      divider
      GhostLabel(fills: !variant.isGlass, tune: ftune) {
        ZStack {
          Text("Record").opacity(video ? 1 : 0)
          Text("Capture").opacity(video ? 0 : 1)
        }
        .foregroundStyle(video ? AnyShapeStyle(S.recordText) : variant == .f ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, S.itemPadding)
      }
      .badge("↩", hints, extra: extra)
    }
    .padding(S.inset)
    .background { if !variant.isGlass { solidSurface } }
    .modifier(
      GlassIfNeeded(
        on: variant.isGlass, tint: variant.glassTint, underlay: variant.underlay,
        reduceTransparency: tune.reduceTransparency,
        shape: RoundedRectangle(cornerRadius: G.radius, style: .continuous))
    )
    .overlay {
      if variant == .f && tune.increaseContrast {
        RoundedRectangle(cornerRadius: G.radius, style: .continuous)
          .strokeBorder(.white.opacity(Tune.outlineIC), lineWidth: 1)
      }
    }
    .environment(\.colorScheme, .dark)
    .fixedSize()
    .focusable()
    .focusEffectDisabled()
    .focused($focused)
    .onAppear { focused = true }
    .onKeyPress(characters: .letters) { press in
      // Keyboard changes jump: the eye is on the key, not the bar.
      switch press.characters.lowercased() {
      case "s": video = false
      case "v": video = true
      case "a": target = "Area"
      case "w": target = "Window"
      case "d": target = "Display"
      default: return .ignored
      }
      return .handled
    }
    .padding(S.margin)
    .padding(.bottom, S.hintStrip)
  }

  private var extra: CGFloat { variant.isGlass ? 0 : S.groupPadding }
  private var ftune: Tune? { variant == .f ? tune : nil }

  @ViewBuilder private var divider: some View {
    if variant == .f {
      Rectangle()
        .fill(.white.opacity(tune.dividerOpacity))
        .frame(width: 1, height: Tune.dividerHeight)
        .padding(.horizontal, Tune.dividerSpace)
    }
  }

  private var solidSurface: some View {
    let shape = RoundedRectangle(cornerRadius: S.radius, style: .continuous)
    return shape.fill(S.surface)
      .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1))
      .overlay(shape.stroke(.black.opacity(0.6), lineWidth: 0.5).padding(-0.25))
      .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
      .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
  }

  @ViewBuilder private func group(@ViewBuilder _ content: () -> some View) -> some View {
    switch variant {
    case .a:
      let shape = RoundedRectangle(cornerRadius: S.groupRadius, style: .continuous)
      HStack(spacing: 0, content: content)
        .padding(S.groupPadding)
        .background(shape.fill(.white.opacity(S.groupFill)))
    case .c, .e35, .e50, .e50u, .f:
      HStack(spacing: G.itemGap, content: content)
    case .d:
      if #available(macOS 26, *) {
        GlassEffectContainer(spacing: G.itemGap) { HStack(spacing: G.itemGap, content: content) }
      } else {
        HStack(spacing: G.itemGap, content: content)
      }
    }
  }

  private func option(
    _ title: String, _ icon: String, _ key: String, _ selected: Bool, lozenge: String,
    _ action: @escaping () -> Void
  ) -> some View {
    GhostLabel(selected: selected, fills: !variant.isGlass, forceHover: hovered == title, tune: ftune) {
      HStack(spacing: S.itemSpacing) {
        Image(systemName: icon).font(.system(size: 15))
        Text(title)
      }
      .padding(.horizontal, S.itemPadding)
    }
    .background { if selected && variant.slidesLozenge { lozengeView(lozenge) } }
    .modifier(GlassLozenge(on: selected && variant == .d, id: lozenge, ns: ns))
    .onTapGesture { withAnimation(variant.isGlass ? G.slide : nil, action) }
    .badge(key, hints, extra: extra)
  }

  private func lozengeView(_ id: String) -> some View {
    RoundedRectangle(cornerRadius: S.itemRadius, style: .continuous)
      .fill(.white.opacity(variant == .f ? tune.lozenge : G.lozengeFill))
      .matchedGeometryEffect(id: id, in: ns)
  }
}

/// D's lozenge: the selected label itself becomes interactive glass, so the label stays on
/// top of the glass instead of under it.
struct GlassLozenge: ViewModifier {
  let on: Bool
  let id: String
  let ns: Namespace.ID
  func body(content: Content) -> some View {
    if #available(macOS 26, *), on {
      content
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: S.itemRadius))
        .glassEffectID(id, in: ns)
    } else {
      content
    }
  }
}

struct GlassIfNeeded<Sh: Shape>: ViewModifier {
  let on: Bool
  var tint = 0.0
  var underlay = false
  var reduceTransparency = false
  let shape: Sh
  func body(content: Content) -> some View {
    if on {
      content.modifier(
        ControlSurface(
          shape: shape, tint: tint, underlay: underlay,
          simulateReduceTransparency: reduceTransparency))
    } else {
      content
    }
  }
}

/// Three backdrops so glass legibility is judged honestly.
enum Backdrop: String, CaseIterable, Identifiable {
  var id: String { rawValue }
  case dark, light, color

  @ViewBuilder var view: some View {
    switch self {
    case .dark: Color(red: 0.11, green: 0.12, blue: 0.14)
    case .color:
      LinearGradient(
        colors: [.purple, .pink, .orange, .teal], startPoint: .topLeading, endPoint: .bottomTrailing)
    case .light:
      VStack(alignment: .leading, spacing: 9) {
        Color(red: 0.1, green: 0.35, blue: 0.85).frame(height: 30)
        ForEach(0..<9, id: \.self) { i in
          HStack(spacing: 6) {
            ForEach(0..<6, id: \.self) { j in
              Capsule().fill(Color(white: (i + j) % 4 == 0 ? 0.2 : 0.55))
                .frame(width: CGFloat(30 + (i * 13 + j * 29) % 70), height: 7)
            }
          }
          .padding(.horizontal, 14)
        }
        Spacer(minLength: 0)
      }
      .background(.white)
    }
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
