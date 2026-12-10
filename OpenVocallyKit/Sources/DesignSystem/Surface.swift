import SwiftUI

/// What a view sits on. The macOS 26 HIG keeps Liquid Glass in the control layer, so content
/// never gets `.control`. The notch is opaque and always black, like the hardware.
public enum Surface: String, CaseIterable, Sendable {
  /// Liquid Glass, for custom controls, or the regular material before macOS 26. Standard
  /// controls, the sidebar and the toolbar get it from the system.
  case control
  /// Liquid Glass tinted 50 % black over a 50 % black fill, for a dark tool floating over any
  /// window, such as the capture bar. A solid #161618 under Reduce Transparency, and the regular
  /// material over the same fill before macOS 26. Its content is drawn in dark mode.
  case darkControl
  /// The notch overlay: always black, so it extends the hardware notch.
  case notch
  /// A standard material, for stat cards, chart panels and grouped lists. It gains a
  /// separator outline under Increase Contrast.
  case card
}

extension View {
  /// A switch in the system green. The mono tint makes an on switch unreadable in dark mode.
  public func switchStyle() -> some View {
    toggleStyle(.switch).tint(SemanticColor.success.color)
  }

  public func surface(_ surface: Surface, in shape: some Shape) -> some View {
    modifier(SurfaceModifier(surface: surface, shape: shape))
  }
}

private struct SurfaceModifier<S: Shape>: ViewModifier {
  let surface: Surface
  let shape: S
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  @ViewBuilder func body(content: Content) -> some View {
    switch surface {
    case .control:
      if #available(macOS 26, *) {
        content.glassEffect(.regular, in: shape)
      } else {
        content.background(.regularMaterial, in: shape)
      }
    case .darkControl:
      let under = Color(nsColor: .black).opacity(DarkControl.tint)
      if reduceTransparency {
        content.background(DarkControl.solid, in: shape)
      } else if #available(macOS 26, *) {
        content
          .background(under, in: shape)
          .glassEffect(.regular.tint(Color(nsColor: .black).opacity(DarkControl.tint)), in: shape)
      } else {
        content.background(under, in: shape).background(.regularMaterial, in: shape)
      }
    case .notch:
      content
        .foregroundStyle(Color(nsColor: .white))
        .background(Color(nsColor: .black), in: shape)
    case .card:
      content
        .background(.regularMaterial, in: shape)
        .overlay {
          if contrast == .increased {
            shape.stroke(SemanticColor.separator.color)
          }
        }
    }
  }
}

/// The dark control's values: the tint on the glass and the fill under it, and the solid fill
/// under Reduce Transparency.
private enum DarkControl {
  static let tint = 0.5
  static let solid = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x18 / 255)
}
