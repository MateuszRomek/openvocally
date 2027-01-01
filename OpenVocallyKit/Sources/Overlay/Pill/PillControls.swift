import DesignSystem
import OverlayCore
import SwiftUI

/// The pill's buttons while a video records. Stop is the whole pill and the trash its trailing end,
/// so the drawn content below can blend freely.
struct PillControls: View {
  let drawing: PillDrawing
  let isStill: Bool
  let actions: PillActions

  var body: some View {
    HStack(spacing: 0) {
      switch drawing.scene.video?.face {
      case .discardQuestion:
        PillButton("Discard recording", isStill: isStill) { actions.request(.discardVideo) }
          .frame(width: OverlayMetrics.pillDiscardWidth)
        PillButton("Keep recording", isStill: isStill) { actions.send(.video(.keepPressed)) }
      case let face?:
        PillButton("Stop recording", isStill: isStill, highlightsHover: false) { actions.request(.stopVideo) }
          .accessibilityAction(named: "Discard recording") { actions.send(.video(.trashPressed)) }
        if face == .controls {
          PillButton("Discard recording", isStill: isStill) { actions.send(.video(.trashPressed)) }
            .frame(width: OverlayMetrics.pillTrashWidth)
        }
      case nil: Color.clear
      }
    }
    .clipShape(Capsule())
    .contentShape(Capsule())
    .accessibilityElement(children: drawing.scene.video == nil ? .ignore : .contain)
    .accessibilityLabel(
      drawing.scene.video?.face == .discardQuestion ? "Discard recording?" : drawing.accessibilityLabel
    )
    .allowsHitTesting(!drawing.holdsButtons)
    .accessibilityHidden(!drawing.isShown || drawing.holdsButtons)
  }
}

private struct PillButton: View {
  let title: String
  let isStill: Bool
  let highlightsHover: Bool
  let action: () -> Void
  @State private var isHovered = false

  init(
    _ title: String, isStill: Bool, highlightsHover: Bool = true, action: @escaping () -> Void
  ) {
    self.title = title
    self.isStill = isStill
    self.highlightsHover = highlightsHover
    self.action = action
  }

  var body: some View {
    Button(action: action) { Color.clear }
      .buttonStyle(Lightened(isStill: isStill, isHovered: isHovered && highlightsHover))
      .onPointerInside { isHovered = $0 }
      .help(title)
      .accessibilityLabel(title)
  }

  private struct Lightened: ButtonStyle {
    let isStill: Bool
    let isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
      let light =
        configuration.isPressed
        ? OverlayMetrics.pillPressed : isHovered ? OverlayMetrics.pillHovered : 0
      configuration.label
        .background(Color(nsColor: .white).opacity(light))
        .contentShape(Rectangle())
        .animation(Motion.press.resolved(reduceMotion: isStill), value: light)
    }
  }
}
