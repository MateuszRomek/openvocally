#if FEATURE_CAPTURE
  import AppKit
  import DesignSystem
  import DictationCore
  import OverlayCore
  import SwiftUI

  /// Shows the capture pill just under the dictation notch, on the display that shows it. Its
  /// panel sits one level above the capture overlay's panels, so the pill stays clickable while
  /// the overlay dims the screen. A click on the screenshots pill acts as the Capture key; while a
  /// video records the pill is the Stop wing, in a panel sized for its widest state so its hover
  /// never moves the panel, taking clicks only on its shape.
  @MainActor public final class CapturePillPanel {
    private var panel: NSPanel?
    private var hosting: ClickHostingView?
    private let model = CapturePillModel()
    private var anchor: NotchAnchor?
    private(set) var tally = CaptureTally.empty

    /// `press` is a click on the screenshots pill; `stop` and `discard` come from the Stop wing.
    public init(press: @escaping () -> Void, stop: @escaping () -> Void, discard: @escaping () -> Void) {
      model.press = press
      model.stop = stop
      model.discard = discard
    }

    /// The Capture key's label, shown on the Stop wing's hover.
    public var keyLabel: String? {
      get { model.keyLabel }
      set { model.keyLabel = newValue }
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

    private func present() {
      let panel = panel ?? makePanel()
      guard let hosting, let anchor = anchor ?? Self.primaryAnchor() else { return }
      let recording = if case .recording = model.shown { true } else { false }
      hosting.takesClicks = !recording
      let size = recording ? Self.wingSize(keyLabel: model.keyLabel) : hosting.fittingSize
      let frame = anchor.frame(below: size, gap: Space.xs.points)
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
      hosting.onClick = { [model] in model.press() }
      hosting.hitRect = { [model] in model.wingFrame }
      hosting.onResize = { [weak self] in
        guard let self, self.tally.shown != nil else { return }
        self.present()
      }
      panel.contentView = hosting
      self.panel = panel
      self.hosting = hosting
      return panel
    }

    /// The Stop wing at its widest, hovered, so the panel never resizes under the pointer.
    private static func wingSize(keyLabel: String?) -> CGSize {
      let probe = NSHostingView(
        rootView: CaptureStopWing(since: .now, elapsed: .seconds(599), keyLabel: keyLabel, forcesHover: true))
      let hovered = probe.fittingSize
      probe.rootView = CaptureStopWing(
        since: .now, elapsed: .seconds(599), keyLabel: keyLabel, forcesConfirm: true)
      let confirming = probe.fittingSize
      return CGSize(
        width: max(hovered.width, confirming.width), height: max(hovered.height, confirming.height))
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
    var keyLabel: String?
    /// The Stop wing's shape in the hosting view; the panel takes clicks only there.
    var wingFrame = CGRect.zero
    @ObservationIgnored var press: () -> Void = {}
    @ObservationIgnored var stop: () -> Void = {}
    @ObservationIgnored var discard: () -> Void = {}
  }

  private struct CapturePillRoot: View {
    let model: CapturePillModel

    var body: some View {
      switch model.shown {
      case .screenshots(let count, _):
        CapturePill(.screenshots(count: count, last: model.thumbnail), action: model.press)
      case .recording(let since):
        CaptureStopWing(
          since: since, keyLabel: model.keyLabel, stop: model.stop, discard: model.discard,
          shapeFrame: { model.wingFrame = $0 }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      }
    }
  }

  /// Takes the screenshots pill's click itself: the panel never becomes key. The Stop wing's
  /// buttons take their own clicks, and only on the wing's shape.
  private final class ClickHostingView: NSHostingView<CapturePillRoot> {
    var onClick: () -> Void = {}
    var takesClicks = true
    var hitRect: () -> CGRect = { .zero }
    /// The label can widen while the pill shows, such as a clock passing 9:59.
    var onResize: () -> Void = {}

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
      if !takesClicks, !hitRect().contains(convert(point, from: superview)) { return nil }
      return super.hitTest(point)
    }
    override func mouseDown(with event: NSEvent) {
      if !takesClicks { super.mouseDown(with: event) }
    }
    override func mouseUp(with event: NSEvent) {
      guard takesClicks else { return super.mouseUp(with: event) }
      guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
      onClick()
    }
    override func invalidateIntrinsicContentSize() {
      super.invalidateIntrinsicContentSize()
      Task { @MainActor [weak self] in self?.onResize() }
    }
  }
#endif
