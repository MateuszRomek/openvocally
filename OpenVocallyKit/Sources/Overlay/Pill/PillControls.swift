import DesignSystem
import OverlayCore
import SwiftUI

/// The pill's buttons while a video records. Stop is the whole pill and the trash its trailing end,
/// so the drawn content below can blend freely.
struct PillControls: View {
  let drawing: PillDrawing
  let isStill: Bool
  let isPointerInside: Bool
  let actions: PillActions
  /// The title of the button under the pointer, one for all. A panel that lets the pointer go may
  /// report the next button it is on and never the exit from the last.
  @State private var hovered: String?

  var body: some View {
    HStack(spacing: 0) {
      switch drawing.scene.video?.face {
      case .discardQuestion:
        PillButton(
          "Discard recording", isStill: isStill, highlightsHover: isPointerInside, hovered: $hovered,
          action: actions.discard
        )
        .frame(width: OverlayMetrics.pillDiscardWidth)
        PillButton(
          "Keep recording", isStill: isStill, highlightsHover: isPointerInside, hovered: $hovered,
          action: actions.keep)
      case let face?:
        PillButton(
          "Stop recording", isStill: isStill, highlightsHover: false, hovered: $hovered, action: actions.stop
        )
        .accessibilityAction(named: "Discard recording", actions.trash)
        if face == .controls {
          PillButton("Discard recording", isStill: isStill, hovered: $hovered, action: actions.trash)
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
    .accessibilityHidden(!drawing.isShown)
  }
}

private struct PillButton: View {
  let title: String
  let isStill: Bool
  let highlightsHover: Bool
  let action: () -> Void
  @Binding var hovered: String?

  init(
    _ title: String, isStill: Bool, highlightsHover: Bool = true, hovered: Binding<String?>,
    action: @escaping () -> Void
  ) {
    self.title = title
    self.isStill = isStill
    self.highlightsHover = highlightsHover
    _hovered = hovered
    self.action = action
  }

  var body: some View {
    Button(action: action) { Color.clear }
      .buttonStyle(Lightened(isStill: isStill, isHovered: hovered == title && highlightsHover))
      .onHover { if $0 { hovered = title } else if hovered == title { hovered = nil } }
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
