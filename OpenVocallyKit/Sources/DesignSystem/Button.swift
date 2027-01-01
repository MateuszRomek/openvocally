import SwiftUI

/// What a button does, which sets its weight. Each case wraps a system style, so buttons keep
/// the native press, focus and Liquid Glass behavior.
public enum ButtonVariant: String, CaseIterable, Sendable {
  /// The one action a screen is for. At most one per view.
  case primary
  case secondary
  /// Inline actions in rows and banners, without a bezel.
  case quiet
  /// A fact in a line of text, or a header's link, that opens more about itself. Bare at rest, with
  /// a wash under the pointer.
  case inline
  /// Deletes or discards something the user can't get back.
  case destructive
}

/// The window default is `regular`; `small` fits rows and banners.
public enum ControlScale: String, CaseIterable, Sendable {
  case small
  case regular
  case large

  public var controlSize: ControlSize {
    switch self {
    case .small: .small
    case .regular: .regular
    case .large: .large
    }
  }
}

extension View {
  public func appButton(_ variant: ButtonVariant = .secondary, size: ControlScale = .regular)
    -> some View
  {
    modifier(AppButtonModifier(variant: variant)).controlSize(size.controlSize)
  }
}

private struct AppButtonModifier: ViewModifier {
  let variant: ButtonVariant
  /// The room `.accessoryBar` keeps beside its label for the wash. Taken back, so the label lines up
  /// with the text around it.
  private static let accessoryBarInset: CGFloat = 10

  @ViewBuilder func body(content: Content) -> some View {
    switch variant {
    case .primary: content.buttonStyle(.borderedProminent).tint(.token(.accent))
    case .secondary: content.buttonStyle(.bordered)
    case .quiet: content.buttonStyle(.borderless)
    case .inline: content.buttonStyle(.accessoryBar).padding(.horizontal, -Self.accessoryBarInset)
    case .destructive: content.buttonStyle(.borderedProminent).tint(.token(.destructive))
    }
  }
}

/// A borderless button that answers the press at once: it shrinks to `Motion.pressScale`, or dims
/// under Reduce Motion.
struct PressFeedbackStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    let pressed = configuration.isPressed
    configuration.label
      .padding(.xxs)
      .contentShape(.rect)
      .scaleEffect(pressed && !reduceMotion ? Motion.pressScale : 1)
      .opacity(pressed && reduceMotion ? Motion.pressDim : 1)
      .animation(Motion.press.resolved(reduceMotion: reduceMotion), value: pressed)
  }
}
