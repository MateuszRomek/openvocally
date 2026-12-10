#if FEATURE_CAPTURE
  import AVFoundation
  import AppKit
  import DesignSystem
  import DictationCore
  import ImageIO
  import Paste
  import Quartz
  import Storage
  import SwiftUI
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "transcripts")

  extension EnvironmentValues {
    @Entry var capturesFolder: URL?
  }

  /// A transcript's captures, read on their own so the text never waits for them. A capture
  /// whose file is gone shows as deleted; none show when they cannot be read.
  struct TranscriptCaptures: View {
    let id: TranscriptItem.ID
    let database: AppDatabase
    @State private var captures: [SavedCapture] = []
    @State private var quickLook = CaptureQuickLook()
    @Environment(\.capturesFolder) private var capturesFolder

    var body: some View {
      VStack(spacing: 0) {
        if !captures.isEmpty {
          CaptureRow(count: captures.count) {
            ForEach(Array(captures.enumerated()), id: \.element.file) { index, capture in
              SavedCaptureTile(capture: capture, number: index + 1) {
                quickLook.toggle(capture.file, among: captures.filter { !$0.missing }.map(\.file))
              }
            }
          }
          .background(QuickLookHost(controller: quickLook))
        }
      }
      .task(id: id) {
        guard let folder = capturesFolder else { return }
        do {
          let read = try await database.captures(transcriptID: id)
          guard !Task.isCancelled else { return }
          captures = await SavedCapture.load(read, in: folder)
        } catch is CancellationError {
        } catch {
          logger.error("Reading captures failed: \(String(describing: error), privacy: .private)")
        }
      }
    }
  }

  /// One saved capture with its file, its pixel aspect and whether the file is still there.
  struct SavedCapture: Sendable, Equatable {
    let file: URL
    let kind: CaptureTile.Kind
    let source: String?
    let missing: Bool
    var aspect: CGFloat? = nil

    /// Reads each file's existence and pixel size without decoding it, so tiles take their width
    /// before their thumbnails arrive.
    @concurrent static func load(_ captures: [DictationCore.ScreenCapture], in folder: URL) async
      -> [SavedCapture]
    {
      var loaded: [SavedCapture] = []
      for capture in captures {
        guard let attachment = PasteAttachment(capture, in: folder) else { continue }
        let missing = !FileManager.default.fileExists(atPath: attachment.file.path)
        let kind: CaptureTile.Kind
        let aspect: CGFloat?
        switch capture.kind {
        case .screenshot:
          kind = .screenshot
          aspect = missing ? nil : imageAspect(attachment.file)
        case .video(let duration):
          kind = .video(
            duration: Duration.seconds(duration.components.seconds).formatted(.time(pattern: .minuteSecond)))
          aspect = missing ? nil : await videoAspect(attachment.file)
        }
        loaded.append(
          SavedCapture(
            file: attachment.file, kind: kind, source: capture.source, missing: missing, aspect: aspect))
      }
      return loaded
    }

    private static func imageAspect(_ file: URL) -> CGFloat? {
      guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
        let height = properties[kCGImagePropertyPixelHeight] as? CGFloat, width > 0, height > 0
      else { return nil }
      let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
      return (5...8).contains(orientation) ? height / width : width / height
    }

    private static func videoAspect(_ file: URL) async -> CGFloat? {
      guard let track = try? await AVURLAsset(url: file).loadTracks(withMediaType: .video).first,
        let (size, transform) = try? await track.load(.naturalSize, .preferredTransform)
      else { return nil }
      let shown = size.applying(transform)
      return shown.height != 0 ? abs(shown.width / shown.height) : nil
    }

    /// Decodes only a tile-sized image, off the main actor: a screenshot's pixels or a video's
    /// first frame.
    @concurrent static func thumbnail(_ capture: SavedCapture) async -> NSImage? {
      guard !capture.missing else { return nil }
      let maxPixels = CaptureTileStyle.maxWidth * 2
      let image: CGImage?
      switch capture.kind {
      case .screenshot:
        guard let source = CGImageSourceCreateWithURL(capture.file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: maxPixels,
          kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      case .video:
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: capture.file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
        image = try? await generator.image(at: .zero).image
      }
      return image.map { NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)) }
    }
  }

  /// A tile that opens on click, previews in Quick Look on Space and drags out as its file.
  private struct SavedCaptureTile: View {
    let capture: SavedCapture
    let number: Int
    let quickLook: () -> Void
    @State private var image: NSImage?
    @FocusState private var focused: Bool

    private var name: String { capture.file.lastPathComponent }
    private var label: String {
      let kind = capture.kind == .screenshot ? "Screenshot" : "Recording"
      return [
        "\(kind) \(number)", capture.source, capture.missing ? "deleted" : nil,
      ].compactMap(\.self).joined(separator: ", ")
    }

    var body: some View {
      CaptureTile(
        image: image, aspect: capture.aspect, kind: capture.kind, number: number, source: capture.source,
        missing: capture.missing, focusRing: focused
      )
      .focusable()
      .focused($focused)
      .focusEffectDisabled()
      .onKeyPress(.space) {
        guard !capture.missing else { return .ignored }
        quickLook()
        return .handled
      }
      .onTapGesture { open() }
      .modifier(FileDrag(file: capture.missing ? nil : capture.file))
      .contextMenu { menu }
      .help(capture.missing ? "File deleted" : name)
      .accessibilityElement()
      .accessibilityLabel(label)
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { open() }
      .accessibilityAction(named: "Quick Look") { if !capture.missing { quickLook() } }
      .task(id: capture.file) { image = await SavedCapture.thumbnail(capture) }
    }

    private func open() {
      if !capture.missing { NSWorkspace.shared.open(capture.file) }
    }

    @ViewBuilder private var menu: some View {
      if capture.missing {
        Button("File deleted") {}.disabled(true)
      } else {
        Button("Open") { open() }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([capture.file]) }
        Button("Copy") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.writeObjects([capture.file as NSURL])
        }
      }
    }
  }

  /// Drags out the file; a missing file has no drag at all.
  private struct FileDrag: ViewModifier {
    let file: URL?

    func body(content: Content) -> some View {
      if let file {
        content.onDrag { NSItemProvider(object: file as NSURL) }
      } else {
        content
      }
    }
  }

  /// Puts its controller in the window's responder chain, so the Quick Look panel finds it.
  private struct QuickLookHost: NSViewRepresentable {
    let controller: CaptureQuickLook

    func makeNSView(context: Context) -> HostView {
      let view = HostView()
      view.controller = controller
      return view
    }

    func updateNSView(_ view: HostView, context: Context) {
      if view.controller !== controller {
        view.controller?.detach()
        view.controller = controller
        controller.attach(to: view.window)
      }
    }

    static func dismantleNSView(_ view: HostView, coordinator: ()) {
      view.controller?.detach()
    }

    final class HostView: NSView {
      var controller: CaptureQuickLook?

      override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        controller?.attach(to: window)
      }
    }
  }

  /// The Quick Look panel's controller for one transcript's captures. It sits after the window in
  /// the responder chain, takes the panel in `beginPreviewPanelControl` and gives it back in
  /// `endPreviewPanelControl`; the panel's arrow keys move through `files`.
  @MainActor final class CaptureQuickLook: NSResponder, QLPreviewPanelDataSource {
    private var files: [URL] = []
    private var startIndex = 0
    private var controlling = false
    private weak var window: NSWindow?

    func attach(to newWindow: NSWindow?) {
      guard newWindow !== window else { return }
      detach()
      guard let newWindow else { return }
      nextResponder = newWindow.nextResponder
      newWindow.nextResponder = self
      window = newWindow
    }

    func detach() {
      if controlling, QLPreviewPanel.sharedPreviewPanelExists() {
        QLPreviewPanel.shared()?.orderOut(nil)
      }
      guard let window else { return }
      var responder: NSResponder = window
      while let next = responder.nextResponder {
        if next === self {
          responder.nextResponder = nextResponder
          break
        }
        responder = next
      }
      nextResponder = nil
      self.window = nil
      files = []
    }

    func toggle(_ file: URL, among files: [URL]) {
      guard let panel = QLPreviewPanel.shared() else { return }
      if controlling, panel.isVisible, self.files.indices.contains(panel.currentPreviewItemIndex),
        self.files[panel.currentPreviewItemIndex] == file
      {
        panel.orderOut(nil)
        return
      }
      self.files = files
      startIndex = files.firstIndex(of: file) ?? 0
      if controlling {
        panel.reloadData()
        panel.currentPreviewItemIndex = startIndex
      } else {
        panel.updateController()
        panel.makeKeyAndOrderFront(nil)
      }
    }

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
      MainActor.assumeIsolated { !files.isEmpty }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
      MainActor.assumeIsolated {
        controlling = true
        panel.dataSource = self
        panel.reloadData()
        panel.currentPreviewItemIndex = startIndex
      }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
      MainActor.assumeIsolated {
        controlling = false
        panel.dataSource = nil
        files = []
      }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
      MainActor.assumeIsolated { files.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)!
    {
      MainActor.assumeIsolated { files[index] as NSURL }
    }
  }
#endif
