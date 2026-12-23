import SwiftUI

/// A value that moves on its own animation, handed to `content` at every step.
struct Sprung<Value: VectorArithmetic & Sendable, Content: View>: View {
  let value: Value
  let animation: Animation?
  /// Ends a move at once, where it was going. The next one starts from there.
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
    // The flag is part of what moves, so a cut is a change even when the value stays.
    Reader(animatableData: AnimatablePair(value, isCut ? 1 : 0), end: isCut ? value : nil) { step in
      // The cut is for this value alone, not for what the content changes in the same update.
      content(step).transaction { if isCut { $0.animation = nil } }
    }
    .animation(isCut ? Animation(Cut()) : animation, value: value)
    .transaction(value: isCut) { if isCut { $0.animation = Animation(Cut()) } }
  }

  private struct Reader<Step: View>: View, Animatable {
    nonisolated var animatableData: AnimatablePair<Value, Double>
    /// A cut takes effect a frame late, so its own frame shows the end already.
    let end: Value?
    @ViewBuilder let content: (Value) -> Step

    var body: some View { content(end ?? animatableData.first) }
  }
}

/// Takes the place of the animation that runs and is over at once. A change without an
/// animation would leave the running one in place.
private struct Cut: CustomAnimation {
  func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
    nil
  }

  func shouldMerge<V: VectorArithmetic>(
    previous: Animation, value: V, time: TimeInterval, context: inout AnimationContext<V>
  ) -> Bool {
    true
  }
}
