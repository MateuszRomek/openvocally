import SwiftUI

/// Which ends of a scrolling row or list hide content and get the fade.
struct ScrollEdges: Equatable, Sendable {
  var leading = false
  var trailing = false

  init(leading: Bool = false, trailing: Bool = false) {
    self.leading = leading
    self.trailing = trailing
  }

  init(offset: CGFloat, visible: CGFloat, content: CGFloat) {
    leading = offset > 1
    trailing = offset + visible < content - 1
  }
}

extension View {
  /// Fades the ends of a scroll view that hide content. It masks the content itself, so the ends
  /// blend into whatever is behind. `initially` holds until the first layout.
  func fadesHiddenEnds(
    _ axis: Axis, over length: CGFloat, initially edges: ScrollEdges = ScrollEdges()
  ) -> some View {
    modifier(ScrollFade(axis: axis, length: length, edges: edges))
  }
}

private struct ScrollFade: ViewModifier {
  let axis: Axis
  let length: CGFloat
  @State var edges: ScrollEdges

  func body(content: Content) -> some View {
    content
      .mask {
        let stack =
          axis == .horizontal ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        stack {
          fade(from: edges.leading ? .clear : .black, to: .black)
          Color.black
          fade(from: .black, to: edges.trailing ? .clear : .black)
        }
      }
      .onScrollGeometryChange(for: ScrollEdges.self) { [axis] geometry in
        axis == .horizontal
          ? ScrollEdges(
            offset: geometry.contentOffset.x, visible: geometry.containerSize.width,
            content: geometry.contentSize.width)
          : ScrollEdges(
            offset: geometry.contentOffset.y, visible: geometry.containerSize.height,
            content: geometry.contentSize.height)
      } action: { _, new in
        edges = new
      }
  }

  private func fade(from start: Color, to end: Color) -> some View {
    LinearGradient(
      colors: [start, end], startPoint: axis == .horizontal ? .leading : .top,
      endPoint: axis == .horizontal ? .trailing : .bottom
    )
    .frame(width: axis == .horizontal ? length : nil, height: axis == .vertical ? length : nil)
  }
}
