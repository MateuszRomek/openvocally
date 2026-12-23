import AppKit
import OverlayCore
import SwiftUI

/// The pill on one display: its window, its view and what it draws.
@MainActor final class PillPanel {
  let panel: NSPanel
  let model: PillPanelModel
  var onShapes: () -> Void = {}
  var onPointer: () -> Void = {}
  private let hosting: PillHostingView
  private lazy var relay = PointerRelay { [weak self] in self?.onPointer() }

  init(
    voice: VoiceMeter, thumbnails: PillThumbnails, reduceMotion: Bool?, increasesContrast: Bool,
    screen: ScreenGeometry, fallbackMenuBarHeight: CGFloat, actions: PillActions
  ) {
    let panel = NonActivatingPanel.overlay(size: OverlayMetrics.pillCanvas)
    // Above the capture overlay, so Stop and the list stay in reach while it dims the screen.
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    let model = PillPanelModel(
      placement: PillPlacement(screen, fallbackMenuBarHeight: fallbackMenuBarHeight),
      increasesContrast: increasesContrast)
    let hosting = PillHostingView(
      rootView: PillRoot(
        model: model, voice: voice, thumbnails: thumbnails, reduceMotion: reduceMotion, actions: actions))
    hosting.sizingOptions = []
    panel.contentView = hosting
    self.panel = panel
    self.model = model
    self.hosting = hosting
    panel.setFrame(model.placement.panelFrame(on: screen.frame), display: false)
    model.onShapes = { [weak self] in self?.onShapes() }
  }

  var shapes: PillShapes { model.shapes }

  /// `point` is in global screen points.
  func target(at point: CGPoint) -> HoverTarget? { shapes.target(at: inView(point)) }

  private func inView(_ point: CGPoint) -> CGPoint {
    CGPoint(x: point.x - panel.frame.minX, y: panel.frame.maxY - point.y)
  }

  /// `point` is in global screen points, nil when the pointer is not this panel's to take. `lights`
  /// tells the pill where it is, so what is there lights up.
  func takePointer(at point: CGPoint?, lights: Bool) {
    let location = point.map(inView).flatMap { shapes.target(at: $0) == nil ? nil : $0 }
    let takes = location != nil
    if panel.ignoresMouseEvents == takes {
      panel.ignoresMouseEvents = !takes
      relay.follow(takes, in: hosting)
    }
    let lit = lights ? location : nil
    if model.pointer != lit { model.pointer = lit }
  }

  func place(on screen: ScreenGeometry, fallbackMenuBarHeight: CGFloat) {
    let placement = PillPlacement(screen, fallbackMenuBarHeight: fallbackMenuBarHeight)
    panel.setFrame(placement.panelFrame(on: screen.frame), display: false)
    guard placement != model.placement else { return }
    model.placement = placement
    draw()
  }

  /// Draws a recording frame at alpha 0, then the hidden scene, which shows nothing. The panel
  /// then stays ordered in at alpha 1: there is no animation completion to hide it after, and
  /// ordering out strands it off full-screen Spaces: when a full-screen Space closes while a panel
  /// is ordered out, the window server drops the panel from every other full-screen Space,
  /// despite `canJoinAllSpaces`, until the app quits.
  func prewarm() {
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    model.drawing = PillSample.recording.drawing
    draw()
    model.drawing = .hidden
    draw()
    panel.alphaValue = 1
  }

  var isShown: Bool { panel.isVisible && panel.alphaValue > 0 && model.drawing.isShown }

  func draw() {
    hosting.layoutSubtreeIfNeeded()
    panel.displayIfNeeded()
  }
}

@MainActor @Observable final class PillPanelModel {
  /// Each drawing is made from the one before it, so every display keeps its own.
  var drawing = PillDrawing.hidden
  var placement: PillPlacement
  var increasesContrast: Bool
  /// In the panel's view, nil while no drawn shape is under it.
  var pointer: CGPoint?
  /// As drawn now. Written by the view, so nothing in it may observe this.
  @ObservationIgnored var shapes = PillShapes.none { didSet { onShapes() } }
  @ObservationIgnored var onShapes: () -> Void = {}

  init(placement: PillPlacement, increasesContrast: Bool) {
    self.placement = placement
    self.increasesContrast = increasesContrast
  }
}

/// Takes a click only on a drawn shape, also in the moment before the panel lets the pointer go.
private final class PillHostingView: NSHostingView<PillRoot> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard rootView.model.shapes.target(at: convert(point, from: superview)) != nil else { return nil }
    return super.hitTest(point)
  }
}

/// The hosting root, created once per panel and never replaced.
private struct PillRoot: View {
  let model: PillPanelModel
  let voice: VoiceMeter
  let thumbnails: PillThumbnails
  let reduceMotion: Bool?
  let actions: PillActions

  var body: some View {
    PillView(
      drawing: model.drawing, placement: model.placement, thumbnails: thumbnails.images, actions: actions,
      increasedContrast: model.increasesContrast, onShapes: { model.shapes = $0 }
    )
    .modifier(PointerFeed(model: model))
    // A panel that draws no pixels reports itself occluded when the pill appears, and the
    // entry spring then never shows: the pill pops in at full size.
    .background(alignment: .bottomLeading) {
      Color.black  // allowed: invisible pixel
        .opacity(OverlayMetrics.occlusionAnchorOpacity)
        .frame(width: 1, height: 1)
    }
    .environment(voice)
    .environment(\.reduceMotionOverride, reduceMotion)
  }
}

/// Reads the pointer apart from `PillRoot`, so a move reaches only what asks for it and the pill's
/// own body does not run again.
private struct PointerFeed: ViewModifier {
  let model: PillPanelModel

  func body(content: Content) -> some View {
    content.environment(\.pointerLocation, model.pointer)
  }
}
