#if FEATURE_CAPTURE
  import AppKit
  import DesignSystem
  import DictationCore
  import OverlayCore
  import SwiftUI

  /// Shows the capture pill just under the menu bar on the display under the pointer. Its panel
  /// sits one level above the capture overlay's panels, so the pill stays clickable while the
  /// overlay dims the screen. A click steps the same cycle as the Capture key.
  @MainActor public final class CapturePillPanel {
    private let cycle: CaptureCycle
    private var panel: NSPanel?
    private var hosting: NSHostingView<CapturePillRoot>?
    private let model = CapturePillModel()
    private(set) var tally = CaptureTally.empty

    public init(cycle: CaptureCycle) {
      self.cycle = cycle
    }

    public func update(_ tally: CaptureTally) {
      guard tally != self.tally else { return }
      let thumbnailChanged = tally.lastScreenshot != self.tally.lastScreenshot
      self.tally = tally
      guard let shown = tally.shown else {
        panel?.orderOut(nil)
        return
      }
      if thumbnailChanged { model.thumbnail = tally.lastScreenshot.flatMap(NSImage.init(contentsOf:)) }
      model.shown = shown
      present()
    }

    func click() {
      cycle.press(at: .now())
    }

    private func present() {
      let panel = panel ?? makePanel()
      guard let hosting, let screen = Self.screenUnderPointer() else { return }
      let size = hosting.fittingSize
      let menuBar = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
      let origin = CGPoint(
        x: screen.frame.midX - size.width / 2,
        y: screen.frame.maxY - menuBar - Space.xs.points - size.height)
      panel.setFrame(CGRect(origin: origin, size: size), display: false)
      panel.orderFrontRegardless()
    }

    private func makePanel() -> NSPanel {
      let panel = NonActivatingPanel.overlay(size: .zero)
      panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
      panel.ignoresMouseEvents = false
      panel.sharingType = .none
      let hosting = ClickHostingView(rootView: CapturePillRoot(model: model))
      hosting.onClick = { [weak self] in self?.click() }
      panel.contentView = hosting
      self.panel = panel
      self.hosting = hosting
      return panel
    }

    private static func screenUnderPointer() -> NSScreen? {
      let pointer = NSEvent.mouseLocation
      return NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.screens.first
    }
  }

  @MainActor @Observable private final class CapturePillModel {
    var shown = CaptureTally.Shown.screenshots(count: 0, last: nil)
    var thumbnail: NSImage?
  }

  private struct CapturePillRoot: View {
    let model: CapturePillModel

    var body: some View {
      switch model.shown {
      case .screenshots(let count, _): CapturePill(.screenshots(count: count, last: model.thumbnail))
      case .recording(let since): CapturePill(.recording(since: since))
      }
    }
  }

  /// Takes the click itself: the panel never becomes key, so a SwiftUI button would need a first
  /// click to focus it.
  private final class ClickHostingView: NSHostingView<CapturePillRoot> {
    var onClick: () -> Void = {}

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { onClick() }
  }
#endif
