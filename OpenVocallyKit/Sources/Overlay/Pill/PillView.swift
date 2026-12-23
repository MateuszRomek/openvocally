import AppKit
import DesignSystem
import OverlayCore
import SwiftUI

/// The dictation pill on one display: what happens now, and beside it a drop with what is already
/// captured. It draws one `PillDrawing` in a canvas whose top edge is the screen's.
///
/// Every value that moves has its own spring, keyed on that value alone, so two changes at once
/// never share a curve and an interrupted one keeps its velocity. A settled pill redraws nothing.
struct PillView: View {
  let drawing: PillDrawing
  let placement: PillPlacement
  /// By capture file name.
  var thumbnails: [String: NSImage] = [:]
  var actions = PillActions()
  /// nil follows the hosting view, which does not always hear of the system setting.
  var increasedContrast: Bool?
  /// Pins a row's hover, for the Design Gallery.
  var hoveredRow: String?
  var onShapes: (PillShapes) -> Void = { _ in }
  @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
  @Environment(\.reduceMotionOverride) private var reduceMotionOverride

  var body: some View {
    let isStill = reduceMotionOverride ?? systemReduceMotion
    let rest = PillPose(resting: drawing)
    Group {
      if isStill {
        ZStack {
          if drawing.isShown { canvas(rest, isStill: true).transition(.opacity) }
        }
        .animation(crossfade, value: drawing.isShown)
        .onChange(of: PillShapes(rest, placement: placement), initial: true) { onShapes($1) }
      } else {
        springs(to: rest)
      }
    }
    .frame(
      width: OverlayMetrics.pillCanvas.width, height: OverlayMetrics.pillCanvas.height, alignment: .top
    )
    .environment(\.colorScheme, .dark)
  }

  private var crossfade: Animation? {
    drawing.answersAtOnce || drawing.isPrewarmed ? nil : Motion.pillExit.resolved(reduceMotion: true)
  }

  private func springs(to rest: PillPose) -> some View {
    Sprung(
      rest.emerged, on: drawing.isShown ? placement.enter : placement.exit, isInstant: drawing.isPrewarmed
    ) { emerged in
      Sprung(rest.width, on: .pillResize, isInstant: drawing.isPrewarmed) { width in
        Sprung(rest.dropOut, on: rest.dropOut > 0 ? .dropLeave : .dropReturn, isInstant: drawing.isPrewarmed)
        {
          dropOut in
          Sprung(rest.dropSize.animatableData, on: .listUnfold, isInstant: drawing.isPrewarmed) { size in
            let pose = PillPose(
              emerged: emerged, width: width, dropOut: dropOut,
              dropSize: CGSize(width: size.first, height: size.second))
            ZStack {
              if drawing.isShown || emerged > 0 {
                canvas(pose, isStill: false).transition(.identity)
              }
            }
            .onChange(of: PillShapes(pose, placement: placement), initial: true) { onShapes($1) }
          }
        }
      }
    }
  }

  private func canvas(_ pose: PillPose, isStill: Bool) -> some View {
    PillCanvas(
      drawing: drawing, pose: pose.fitted(to: placement), placement: placement, thumbnails: thumbnails,
      isStill: isStill, crossfade: crossfade, increasedContrast: increasedContrast, hoveredRow: hoveredRow,
      actions: actions)
  }
}

private struct Sprung<Value: VectorArithmetic & Sendable, Content: View>: View {
  let value: Value
  let motion: Motion
  let isInstant: Bool
  let content: (Value) -> Content

  init(
    _ value: Value, on motion: Motion, isInstant: Bool, @ViewBuilder content: @escaping (Value) -> Content
  ) {
    self.value = value
    self.motion = motion
    self.isInstant = isInstant
    self.content = content
  }

  var body: some View {
    Reader(animatableData: value, content: content)
      .animation(isInstant ? nil : motion.animation, value: value)
  }

  private struct Reader: View, Animatable {
    nonisolated var animatableData: Value
    let content: (Value) -> Content

    var body: some View { content(animatableData) }
  }
}

struct PillCanvas: View {
  let drawing: PillDrawing
  let pose: PillPose
  let placement: PillPlacement
  let thumbnails: [String: NSImage]
  let isStill: Bool
  let crossfade: Animation?
  let increasedContrast: Bool?
  let hoveredRow: String?
  let actions: PillActions
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let top = placement.top(emerged: pose.emerged)
    ZStack(alignment: .top) {
      if !isStill {
        EdgeNeck(pillTop: top, pillWidth: pose.width, placement: placement)
          .fill(Color(nsColor: .black))
          .allowsHitTesting(false)
      }
      ZStack(alignment: .top) {
        ink
        PillContentView(drawing: drawing, isStill: isStill)
          .environment(\.pillWidth, isStill ? nil : pose.width)
          .opacity(isStill ? 1 : pose.contentOpacity(isShown: drawing.isShown, on: placement))
          // Without this the entrance's spring would fade a press in.
          .animation(drawing.isShown ? nil : placement.exit.animation, value: drawing.isShown)
          // A view on its way out keeps the place it had. In a group of one size that place moves
          // with the pill and never shifts sideways when the next content is narrower.
          .frame(width: OverlayMetrics.pillCanvas.width, height: OverlayMetrics.pillHeight)
          .geometryGroup()
          .frame(width: pose.width, height: OverlayMetrics.pillHeight)
          // Under Reduce Motion what leaves dissolves over its own shape, not over the next one's.
          .clipShape(Capsule().inset(by: isStill ? -OverlayMetrics.pillCanvas.width : 0))
          // The content comes out from under the housing at full opacity, never over it.
          .clipShape(BelowLine(y: placement.origin - top))
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        PillControls(drawing: drawing, isStill: isStill, actions: actions)
          .frame(width: pose.width, height: OverlayMetrics.pillHeight)
        if pose.showsDrop {
          PillDrop(
            drawing: drawing, pose: pose, thumbnails: thumbnails, isStill: isStill, hoveredRow: hoveredRow,
            actions: actions
          )
          .transition(isStill ? .opacity : .identity)
          // A view on its way out would otherwise sink under the ink.
          .zIndex(1)
        }
      }
      .animation(isStill ? crossfade : nil, value: pose.showsDrop)
      .offset(y: top)
    }
    .foregroundStyle(Color(nsColor: .white))
    .frame(
      width: OverlayMetrics.pillCanvas.width, height: OverlayMetrics.pillCanvas.height, alignment: .top
    )
    .clipShape(BelowLine(y: placement.clipTop))
  }

  /// Black like the hardware. Under Reduce Motion one shape dissolves into the next: their alphas
  /// add up, so what both cover stays black.
  private var ink: some View {
    let isContrast = increasedContrast ?? (contrast == .increased)
    let shape = PillShape(pose: pose)
    // A rim would cross the neck, so it comes as the neck goes.
    let parted = LiquidNeck(edgeOf: placement, pillWidth: pose.width)
      .cleared(gap: placement.top(emerged: pose.emerged) - placement.origin)
    return ZStack {
      shape
        .fill(Color(nsColor: .black))
        .overlay {
          shape.stroke(
            Color(nsColor: .white)
              .opacity((isContrast ? OverlayMetrics.pillRimContrast : OverlayMetrics.pillRim) * parted),
            lineWidth: isContrast ? OverlayMetrics.pillRimWidthContrast : OverlayMetrics.pillRimWidth)
        }
        .blendMode(isStill ? .plusLighter : .normal)
        .id(isStill ? pose : nil)
        .transition(isStill ? .opacity : .identity)
    }
    .compositingGroup()
    .animation(isStill ? crossfade : nil, value: isStill ? pose : nil)
    .shadow(
      color: Color(nsColor: .black).opacity(OverlayMetrics.pillShadow * pose.freedom),
      radius: OverlayMetrics.pillShadowRadius, y: OverlayMetrics.pillShadowDrop
    )
    .frame(width: pose.width, height: OverlayMetrics.pillHeight)
    .allowsHitTesting(false)
  }
}
