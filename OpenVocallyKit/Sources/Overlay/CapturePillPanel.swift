#if FEATURE_CAPTURE
  import AVFoundation
  import AppKit
  import DesignSystem
  import DictationCore
  import OverlayCore
  import SwiftUI

  /// Shows the capture pill just under the dictation notch, on the display that shows it. Its
  /// panel sits one level above the capture overlay's panels, so the pill stays clickable while
  /// the overlay dims the screen. Hovering opens the list of captures (the
  /// Capture key, not a click, opens the bar); while a video records the pill is the Stop wing. Either way the
  /// panel is sized for the widest state so a hover never moves it, and takes clicks only on the
  /// drawn shape. It never becomes key, so the app being dictated into keeps focus.
  @MainActor public final class CapturePillPanel {
    private var panel: NSPanel?
    private var hosting: ClickHostingView?
    let model = CapturePillModel()
    private var anchor: NotchAnchor?
    private(set) var tally = CaptureTally.empty

    /// `remove` is a row's trash, with the capture's file name; `stop` and `discard` come from
    /// the Stop wing.
    public init(
      remove: @escaping (String) -> Void, stop: @escaping () -> Void, discard: @escaping () -> Void
    ) {
      model.remove = remove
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
      self.tally = tally
      let files = Set(tally.items.map(\.fileName))
      model.thumbnails = model.thumbnails.filter { files.contains($0.key) }
      guard let shown = tally.shown else {
        panel?.orderOut(nil)
        model.hovering = false
        model.shown = .captures([])
        return
      }
      for item in tally.items where model.thumbnails[item.fileName] == nil { loadThumbnail(item) }
      if shown.isRecording != model.shown.isRecording { model.hovering = false }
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
      guard hosting != nil, let anchor = anchor ?? Self.primaryAnchor() else { return }
      let size =
        switch model.shown {
        case .recording: Self.wingSize(keyLabel: model.keyLabel)
        case .captures(let items): CapturePill.openSize(rows: items.count)
        }
      let frame = anchor.frame(below: size, gap: Space.xs.points)
      guard frame != panel.frame || !panel.isVisible else { return }
      panel.setFrame(frame, display: false)
      panel.orderFrontRegardless()
    }

    private func loadThumbnail(_ item: CaptureTally.Item) {
      guard let file = item.file else { return }
      let scale = displayScale()
      let side = CapturePill.openSize(rows: 1).height * scale * 2
      let isVideo = item.video != nil
      Task {
        let image =
          isVideo
          ? await Self.poster(of: file, maxPixels: side) : await Self.thumbnail(of: file, maxPixels: side)
        guard let image, tally.items.contains(where: { $0.fileName == item.fileName }) else { return }
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        model.thumbnails[item.fileName] = NSImage(cgImage: image, size: size)
      }
    }

    @concurrent private static func poster(of url: URL, maxPixels: CGFloat) async -> CGImage? {
      let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
      return try? await generator.image(at: .zero).image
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
      let hosting = ClickHostingView(rootView: CapturePillRoot(model: model))
      hosting.hitRect = { [model] in model.shapeFrame }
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

  @MainActor @Observable final class CapturePillModel {
    var shown = CaptureTally.Shown.captures([])
    /// Loaded thumbnails and video posters by file name.
    var thumbnails: [String: NSImage] = [:]
    var keyLabel: String?
    /// The drawn shape in the hosting view; the panel takes clicks only there.
    var shapeFrame = CGRect.zero
    /// Owned here, not by the view: an ordered-out panel gets no pointer exit, so `update` clears
    /// it whenever the pill hides.
    var hovering = false
    @ObservationIgnored var remove: (String) -> Void = { _ in }
    @ObservationIgnored var stop: () -> Void = {}
    @ObservationIgnored var discard: () -> Void = {}
  }

  extension CaptureTally.Shown {
    fileprivate var isRecording: Bool {
      if case .recording = self { true } else { false }
    }
  }

  private struct CapturePillRoot: View {
    let model: CapturePillModel

    var body: some View {
      switch model.shown {
      case .captures(let items):
        CapturePill(
          items.map { item in
            CapturePill.Item(
              id: item.fileName, thumbnail: model.thumbnails[item.fileName], video: item.video,
              source: item.source)
          },
          hovering: Binding {
            model.hovering
          } set: {
            model.hovering = $0
          }, remove: model.remove, shapeFrame: { model.shapeFrame = $0 }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      case .recording(let since):
        CaptureStopWing(
          since: since, keyLabel: model.keyLabel, stop: model.stop, discard: model.discard,
          shapeFrame: { model.shapeFrame = $0 }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
      }
    }
  }

  /// Takes clicks only on the drawn pill, list or Stop wing; the rest of the panel lets them
  /// through. The panel never becomes key.
  private final class ClickHostingView: NSHostingView<CapturePillRoot> {
    var hitRect: () -> CGRect = { .zero }
    /// The label can widen while the pill shows, such as a clock passing 9:59.
    var onResize: () -> Void = {}

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
      guard hitRect().contains(convert(point, from: superview)) else { return nil }
      return super.hitTest(point)
    }
    override func invalidateIntrinsicContentSize() {
      super.invalidateIntrinsicContentSize()
      Task { @MainActor [weak self] in self?.onResize() }
    }
  }
#endif
