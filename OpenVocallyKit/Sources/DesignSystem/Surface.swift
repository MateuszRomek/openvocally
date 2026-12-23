import SwiftUI

/// What a view sits on. The macOS 26 HIG keeps Liquid Glass in the control layer, so content
/// never gets `.control`.
public enum Surface: String, CaseIterable, Sendable {
  /// Liquid Glass, for custom controls, or the regular material before macOS 26. Standard
  /// controls, the sidebar and the toolbar get it from the system.
  case control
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

  @ViewBuilder func body(content: Content) -> some View {
    switch surface {
    case .control:
      if #available(macOS 26, *) {
        content.glassEffect(.regular, in: shape)
      } else {
        content.background(.regularMaterial, in: shape)
      }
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
