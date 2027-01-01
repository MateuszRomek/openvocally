#if FEATURE_LEARN_FROM_EDITS
  import AppKit
  import DesignSystem
  import OverlayCore
  import SwiftUI

  /// What the capsule at the word shows. On the way out it still holds its line.
  struct CapsuleDrawing: Equatable {
    var line: OfferLine?
    var isShown = false
    /// No animation from the drawing before it.
    var isCut = false

    var isAdded: Bool { line?.offer.step == .added }
    var width: CGFloat { isAdded ? OfferForm.capsule.height : line?.width ?? OfferForm.capsule.height }
  }

  @MainActor @Observable final class CapsuleModel {
    var drawing = CapsuleDrawing()
    /// nil in a preview, which has no screen.
    var place: CapsulePlace?
    var increasesContrast = false
    /// In the panel's view, nil while it is not on the capsule.
    var pointer: CGPoint?
    /// As drawn now. Written by the view, so nothing in it may observe this.
    @ObservationIgnored var shape: CGRect? { didSet { onMove() } }
    @ObservationIgnored var onMove: () -> Void = {}

    func contains(_ point: CGPoint) -> Bool {
      guard let shape else { return false }
      return Capsule(style: .circular).path(in: shape).contains(point)
    }
  }

  /// The black capsule, on a canvas with room for its shadow. It is in the middle, except near the screen's
  /// edge.
  struct WordCapsuleView: View {
    nonisolated static let canvas = CGSize(width: 400, height: 84)

    let model: CapsuleModel
    var actions = OfferActions()
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.reduceMotionOverride) private var reduceMotionOverride

    var body: some View {
      let drawing = model.drawing
      let isStill = reduceMotionOverride ?? systemReduceMotion
      let fade =
        drawing.isCut ? nil : (drawing.isShown ? Motion.pillSwap : .pillHover).resolved(reduceMotion: isStill)
      ZStack {
        if isStill {
          ZStack {
            if drawing.isShown {
              // Two sizes dissolve into each other. Their alphas add up, so what both cover stays black.
              capsule(drawing, width: drawing.width, isStill: true)
                .offset(x: offset(drawing, width: drawing.width))
                .blendMode(.plusLighter).id(drawing.width).transition(.opacity)
            }
          }
          .animation(fade, value: drawing.isShown ? drawing.width : nil)
          .onChange(of: shape(drawing, width: drawing.width), initial: true) { model.shape = $1 }
        } else {
          springs(drawing, fade: fade)
        }
      }
      .compositingGroup()
      .shadow(
        color: Color(nsColor: .black).opacity(OverlayMetrics.pillShadow),
        radius: OverlayMetrics.pillShadowRadius, y: OverlayMetrics.pillShadowDrop
      )
      .frame(width: Self.canvas.width, height: Self.canvas.height)
      .accessibilityHidden(!drawing.isShown)
      .environment(\.colorScheme, .dark)
    }

    private func springs(_ drawing: CapsuleDrawing, fade: Animation?) -> some View {
      let isShown = drawing.isShown
      let scaling = (isShown ? Motion.pillEnter : .pillHover).animation
      return Sprung(isShown ? 1.0 : 0.0, on: fade, isCut: drawing.isCut) { opacity in
        Sprung(isShown ? 1.0 : Motion.appearScale, on: scaling, isCut: drawing.isCut) { scale in
          Sprung(drawing.width, on: Motion.pillResize.animation, isCut: drawing.isCut) { width in
            ZStack {
              if isShown || opacity > 0 {
                capsule(drawing, width: width, isStill: false)
                  .scaleEffect(scale, anchor: model.place?.isUnder ?? true ? .top : .bottom)
                  .offset(x: offset(drawing, width: width))
                  .opacity(opacity)
                  .allowsHitTesting(isShown)
                  .transition(.identity)
              }
            }
            .onChange(of: shape(drawing, width: width), initial: true) { model.shape = $1 }
          }
        }
      }
    }

    /// The line shrinks to its check around its own middle, also at the screen's edge.
    private func offset(_ drawing: CapsuleDrawing, width: CGFloat) -> CGFloat {
      let width = drawing.isAdded ? max(width, drawing.line?.width ?? width) : width
      return model.place?.offset(at: width) ?? 0
    }

    /// The check keeps the place of the line before it: the second click of a double click on Add
    /// would otherwise land in the app below.
    private func shape(_ drawing: CapsuleDrawing, width: CGFloat) -> CGRect? {
      guard drawing.isShown else { return nil }
      let width = drawing.isAdded ? drawing.line?.width ?? width : width
      let height = OfferForm.capsule.height
      return CGRect(
        x: (Self.canvas.width - width) / 2 + offset(drawing, width: width),
        y: (Self.canvas.height - height) / 2,
        width: width, height: height)
    }

    private func capsule(_ drawing: CapsuleDrawing, width: CGFloat, isStill: Bool) -> some View {
      ZStack {
        Group {
          if drawing.isAdded {
            PillCheck(isStill: isStill).accessibilityElement().accessibilityLabel("Added")
          } else if let line = drawing.line {
            OfferLineView(line: line, isStill: isStill, actions: actions)
              .environment(\.increasesOfferContrast, model.increasesContrast)
          }
        }
        .id(drawing.isAdded)
        .transition(isStill ? .opacity : AnyTransition(PillSwap()))
      }
      .animation(
        drawing.isCut ? nil : Motion.pillSwap.resolved(reduceMotion: isStill), value: drawing.isAdded
      )
      .frame(width: Self.canvas.width, height: OfferForm.capsule.height)
      .geometryGroup()
      .frame(width: width, height: OfferForm.capsule.height)
      .clipShape(Capsule(style: .circular))
      .background { ink }
    }

    private var ink: some View {
      let isContrast = model.increasesContrast
      return Capsule(style: .circular)
        .fill(Color(nsColor: .black))
        .overlay {
          Capsule(style: .circular).stroke(
            Color(nsColor: .white)
              .opacity(isContrast ? OverlayMetrics.pillRimContrast : OverlayMetrics.pillRim),
            lineWidth: isContrast ? OverlayMetrics.pillRimWidthContrast : OverlayMetrics.pillRimWidth)
        }
    }
  }

  /// The capsule's window. It is never key and takes the pointer only on the capsule.
  @MainActor final class CapsulePanel {
    let panel = NonActivatingPanel.overlay(size: WordCapsuleView.canvas)
    let model = CapsuleModel()
    private let hosting: CapsuleHostingView
    private let relay: PointerRelay

    init(reduceMotion: Bool?, actions: OfferActions, onPointer: @escaping @MainActor () -> Void) {
      hosting = CapsuleHostingView(
        rootView: CapsuleRoot(model: model, reduceMotion: reduceMotion, actions: actions))
      hosting.sizingOptions = []
      relay = PointerRelay(onPointer)
      panel.contentView = hosting
      // In before the first offer, or that one misses its entrance. Ordering it out would strand it off
      // full-screen Spaces, like the pill's panels.
      panel.orderFrontRegardless()
    }

    /// AppKit keeps a panel that is on the screen, and with it the last words.
    deinit {
      Task { @MainActor [panel] in panel.close() }
    }

    /// The word's highlight as drawn now, in global screen points.
    var highlight: CGRect? {
      guard let line = model.drawing.line, let shape = model.shape else { return nil }
      return panel.onScreen(line.highlight(in: shape))
    }

    func draw(_ offer: WordOffer) {
      if !model.drawing.isShown {
        // Cut first, so a capsule still on its way out does not slide or fade into this one.
        model.drawing = CapsuleDrawing(isCut: true)
        layOut()
        model.increasesContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
      }
      model.drawing = CapsuleDrawing(line: OfferLine(offer, in: .capsule), isShown: true)
      layOut()
    }

    func move(to place: CapsulePlace) {
      guard model.place != place else { return }
      model.place = place
      panel.setFrame(place.canvas, display: false)
      layOut()
    }

    func hide(atOnce: Bool) {
      guard model.drawing.isShown else { return }
      model.drawing = CapsuleDrawing(
        line: model.drawing.isAdded ? model.drawing.line : model.drawing.line?.leaving, isCut: atOnce)
      layOut()
    }

    /// `point` is in global screen points, nil when nothing shows. Says whether it is on the capsule.
    func takePointer(at point: CGPoint?) -> Bool {
      let location = point.map { CGPoint(x: $0.x - panel.frame.minX, y: panel.frame.maxY - $0.y) }
        .flatMap { model.contains($0) ? $0 : nil }
      let takes = location != nil
      if panel.ignoresMouseEvents == takes {
        panel.ignoresMouseEvents = !takes
        relay.follow(takes, in: hosting)
      }
      if model.pointer != location { model.pointer = location }
      return takes
    }

    private func layOut() {
      hosting.layoutSubtreeIfNeeded()
      panel.displayIfNeeded()
    }
  }

  private final class CapsuleHostingView: NSHostingView<CapsuleRoot> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
      rootView.model.contains(convert(point, from: superview)) ? super.hitTest(point) : nil
    }
  }

  private struct CapsuleRoot: View {
    let model: CapsuleModel
    let reduceMotion: Bool?
    let actions: OfferActions

    var body: some View {
      WordCapsuleView(model: model, actions: actions)
        .environment(\.pointerLocation, model.pointer)
        // A panel that draws no pixels counts as covered, and the entrance then never shows.
        .background(alignment: .bottomLeading) {
          Color.black  // allowed: invisible pixel
            .opacity(OverlayMetrics.occlusionAnchorOpacity)
            .frame(width: 1, height: 1)
        }
        .environment(\.reduceMotionOverride, reduceMotion)
    }
  }
#endif
