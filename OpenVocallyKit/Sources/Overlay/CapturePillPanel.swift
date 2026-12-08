#if FEATURE_CAPTURE
  import AppKit
  import DesignSystem
  import DictationCore
  import OverlayCore
  import SwiftUI

  /// Shows the capture pill just under the dictation notch, on the display that shows it. Its
  /// panel sits one level above the capture overlay's panels, so the pill stays clickable while
  /// the overlay dims the screen. A click steps the same cycle as the Capture key.
  @MainActor public final class CapturePillPanel {
    private let cycle: CaptureCycle
    private var panel: NSPanel?
    private var hosting: ClickHostingView?
    private let model = CapturePillModel()
    private var anchor: NotchAnchor?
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
        model.thumbnail = nil
        return
      }
      if thumbnailChanged { loadThumbnail(tally.lastScreenshot) }
      model.shown = shown
      present()
    }

    /// Moves the pill with the notch; nil keeps it where it is.
    public func follow(_ anchor: NotchAnchor?) {
      guard let anchor, anchor != self.anchor else { return }
      self.anchor = anchor
      if tally.shown != nil { present() }
    }

    func click() {
      cycle.press(at: .now())
    }

    private func present() {
      let panel = panel ?? makePanel()
      guard let hosting, let anchor = anchor ?? Self.primaryAnchor() else { return }
      let frame = anchor.frame(below: hosting.fittingSize, gap: Space.xs.points)
      guard frame != panel.frame || !panel.isVisible else { return }
      panel.setFrame(frame, display: false)
      panel.orderFrontRegardless()
    }

    private func loadThumbnail(_ url: URL?) {
      guard let url else {
        model.thumbnail = nil
        return
      }
      let scale = displayScale()
      let side = max(IconSize.row.points, Space.l.points) * scale * 2
      Task {
        guard let image = await Self.thumbnail(of: url, maxPixels: side),
          url == tally.lastScreenshot, tally.shown != nil
        else { return }
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        model.thumbnail = NSImage(cgImage: image, size: size)
      }
    }

    private func displayScale() -> CGFloat {
      let anchor = anchor ?? Self.primaryAnchor()
      let screen = anchor.flatMap { anchor in
        NSScreen.screens.first { $0.frame.minX <= anchor.notch.midX && anchor.notch.midX < $0.frame.maxX }
      }
      return (screen ?? NSScreen.main)?.backingScaleFactor ?? 2
    }

    @concurrent private static func thumbnail(of url: URL, maxPixels: CGFloat) async -> CGImage? {
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixels,
      ]
      return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func makePanel() -> NSPanel {
      let panel = NonActivatingPanel.overlay(size: .zero)
      panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
      panel.ignoresMouseEvents = false
      panel.sharingType = .none
      let hosting = ClickHostingView(rootView: CapturePillRoot(model: model))
      hosting.onClick = { [weak self] in self?.click() }
      hosting.onResize = { [weak self] in
        guard let self, self.tally.shown != nil else { return }
        self.present()
      }
      model.press = { [weak self] in self?.click() }
      panel.contentView = hosting
      self.panel = panel
      self.hosting = hosting
      return panel
    }

    private static func primaryAnchor() -> NotchAnchor? {
      guard let screen = NSScreen.screens.first else { return nil }
      let reported = NSApp.mainMenu?.menuBarHeight ?? 0
      return NotchAnchor(
        screen, fallbackMenuBarHeight: reported > 0 ? reported : OverlayMetrics.notchSimulated.height)
    }
  }

  @MainActor @Observable private final class CapturePillModel {
    var shown = CaptureTally.Shown.screenshots(count: 0, last: nil)
    var thumbnail: NSImage?
    var press: () -> Void = {}
  }

  private struct CapturePillRoot: View {
    let model: CapturePillModel

    var body: some View {
      switch model.shown {
      case .screenshots(let count, _):
        CapturePill(.screenshots(count: count, last: model.thumbnail), action: model.press)
      case .recording(let since): CapturePill(.recording(since: since), action: model.press)
      }
    }
  }

  /// Takes the click itself: the panel never becomes key, so a SwiftUI button would need a first
  /// click to focus it.
  private final class ClickHostingView: NSHostingView<CapturePillRoot> {
    var onClick: () -> Void = {}
    /// The label can widen while the pill shows, such as a clock passing 9:59.
    var onResize: () -> Void = {}

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
      guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
      onClick()
    }
    override func invalidateIntrinsicContentSize() {
      super.invalidateIntrinsicContentSize()
      Task { @MainActor [weak self] in self?.onResize() }
    }
  }
#endif
