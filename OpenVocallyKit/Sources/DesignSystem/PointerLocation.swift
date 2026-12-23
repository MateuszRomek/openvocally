import SwiftUI

extension EnvironmentValues {
  /// Where the pointer is in the hosting view, in its `global` space. nil while it is on nothing.
  @Entry public var pointerLocation: CGPoint?
}

extension View {
  /// Says when `pointerLocation` comes over this view's frame and when it leaves, also when the view
  /// is what moves.
  ///
  /// `onHover` would miss both: a panel that lets the pointer go and takes it back, and a view that
  /// goes away under a resting pointer, report no exit.
  public func onPointerInside(perform action: @escaping (Bool) -> Void) -> some View {
    modifier(PointerInside(action: action))
  }
}

private struct PointerInside: ViewModifier {
  let action: (Bool) -> Void
  @Environment(\.pointerLocation) private var pointer

  func body(content: Content) -> some View {
    content.onGeometryChange(for: Bool.self) { [pointer] geometry in
      pointer.map(geometry.frame(in: .global).contains) ?? false
    } action: {
      action($0)
    }
  }
}
