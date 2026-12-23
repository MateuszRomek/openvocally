import SwiftUI

/// A value that moves on its own animation, handed to `content` at every step.
struct Sprung<Value: VectorArithmetic & Sendable, Content: View>: View {
  let value: Value
  let animation: Animation?
  /// Shows where a move ends instead of the way there. SwiftUI has no other way to end one early:
  /// a change without an animation leaves the one that runs in place.
  let isCut: Bool
  let content: (Value) -> Content

  init(
    _ value: Value, on animation: Animation?, isCut: Bool = false,
    @ViewBuilder content: @escaping (Value) -> Content
  ) {
    self.value = value
    self.animation = animation
    self.isCut = isCut
    self.content = content
  }

  var body: some View {
    Reader(animatableData: value, end: isCut ? value : nil, content: content)
      .animation(isCut ? nil : animation, value: value)
  }

  private struct Reader: View, Animatable {
    nonisolated var animatableData: Value
    let end: Value?
    let content: (Value) -> Content

    var body: some View { content(end ?? animatableData) }
  }
}
