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
    @Environment(\.capturesFolder) private var capturesFolder

    var body: some View {
      VStack(spacing: 0) {
        if !captures.isEmpty {
          CaptureRow(count: captures.count) {
            ForEach(Array(captures.enumerated()), id: \.element.file) { index, capture in
              SavedCaptureTile(capture: capture, number: index + 1, all: captures)
            }
          }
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

  /// One saved capture with its file and whether the file is still there.
  struct SavedCapture: Sendable, Equatable {
    let file: URL
    let kind: CaptureTile.Kind
    let source: String?
    let missing: Bool

    @concurrent static func load(_ captures: [DictationCore.ScreenCapture], in folder: URL) async
      -> [SavedCapture]
    {
      captures.compactMap { capture in
        guard let attachment = PasteAttachment(capture, in: folder) else { return nil }
        let kind: CaptureTile.Kind =
          switch capture.kind {
          case .screenshot: .screenshot
          case .video(let duration):
            .video(
              duration: Duration.seconds(duration.components.seconds).formatted(.time(pattern: .minuteSecond))
            )
          }
        return SavedCapture(
          file: attachment.file, kind: kind, source: capture.source,
          missing: !FileManager.default.fileExists(atPath: attachment.file.path))
      }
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
    let all: [SavedCapture]
    @State private var image: NSImage?
    @FocusState private var focused: Bool

    private var name: String { capture.file.lastPathComponent }

    var body: some View {
      CaptureTile(
        image: image, kind: capture.kind, number: number, source: capture.source, missing: capture.missing,
        focusRing: focused
      )
      .focusable()
      .focused($focused)
      .focusEffectDisabled()
      .onKeyPress(.space) {
        guard !capture.missing else { return .ignored }
        CaptureQuickLook.shared.toggle(capture.file, among: all.filter { !$0.missing }.map(\.file))
        return .handled
      }
      .onTapGesture { if !capture.missing { NSWorkspace.shared.open(capture.file) } }
      .onDrag { capture.missing ? NSItemProvider() : NSItemProvider(object: capture.file as NSURL) }
      .contextMenu { menu }
      .help(capture.missing ? "File deleted" : name)
      .accessibilityElement()
      .accessibilityLabel(
        "\(capture.kind == .screenshot ? "Screenshot" : "Recording") \(number)\(capture.missing ? ", deleted" : "")"
      )
      .accessibilityAddTraits(.isButton)
      .task(id: capture.file) { image = await SavedCapture.thumbnail(capture) }
    }

    @ViewBuilder private var menu: some View {
      if capture.missing {
        Button("File deleted") {}.disabled(true)
      } else {
        Button("Open") { NSWorkspace.shared.open(capture.file) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([capture.file]) }
        Button("Copy") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.writeObjects([capture.file as NSURL])
        }
      }
    }
  }

  /// Drives the system Quick Look panel for capture tiles.
  @MainActor private final class CaptureQuickLook: NSObject, QLPreviewPanelDataSource {
    static let shared = CaptureQuickLook()
    private var files: [URL] = []

    func toggle(_ file: URL, among files: [URL]) {
      guard let panel = QLPreviewPanel.shared() else { return }
      if panel.isVisible, panel.dataSource === self,
        self.files.indices.contains(panel.currentPreviewItemIndex),
        self.files[panel.currentPreviewItemIndex] == file
      {
        panel.orderOut(nil)
        return
      }
      self.files = files
      panel.dataSource = self
      panel.reloadData()
      panel.currentPreviewItemIndex = files.firstIndex(of: file) ?? 0
      panel.makeKeyAndOrderFront(nil)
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
