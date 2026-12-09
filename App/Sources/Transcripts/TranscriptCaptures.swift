#if FEATURE_CAPTURE
  import AVKit
  import AppKit
  import DesignSystem
  import DictationCore
  import ImageIO
  import Paste
  import Storage
  import SwiftUI

  /// One capture under a transcript: its file and whether it is a video.
  struct CaptureItem: Identifiable, Equatable {
    let file: URL
    let isVideo: Bool

    var id: URL { file }

    init(file: URL, isVideo: Bool) {
      self.file = file
      self.isVideo = isVideo
    }

    init(_ capture: DictationCore.ScreenCapture, in folder: URL) {
      let attachment = PasteAttachment(capture, in: folder)
      file = attachment.file
      isVideo = attachment.kind == .video
    }
  }

  /// A transcript's captures under its text: each video as a player, then the screenshots as
  /// thumbnails that open in the system viewer.
  struct CaptureStrip: View {
    let items: [CaptureItem]
    var thumbnail: @Sendable (URL) async -> NSImage? = CaptureStrip.downsampled

    nonisolated static let thumbnailHeight: CGFloat = 72

    private var videos: [CaptureItem] { items.filter(\.isVideo) }
    private var screenshots: [CaptureItem] { items.filter { !$0.isVideo } }

    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        ForEach(videos) { CaptureVideo(file: $0.file) }
        if !screenshots.isEmpty {
          ScrollView(.horizontal) {
            HStack(spacing: Space.s.points) {
              ForEach(Array(screenshots.enumerated()), id: \.element.id) { index, item in
                CaptureThumbnail(file: item.file, index: index + 1, load: thumbnail)
              }
            }
          }
          .scrollIndicators(.never)
        }
      }
    }

    /// Decodes only a thumbnail-sized image, off the main actor.
    @concurrent static func downsampled(_ file: URL) async -> NSImage? {
      guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: thumbnailHeight * 4,
        kCGImageSourceCreateThumbnailWithTransform: true,
      ]
      guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
        return nil
      }
      return NSImage(cgImage: image, size: .zero)
    }
  }

  private struct CaptureThumbnail: View {
    let file: URL
    let index: Int
    let load: @Sendable (URL) async -> NSImage?

    @State private var image: NSImage?

    var body: some View {
      Button {
        NSWorkspace.shared.open(file)
      } label: {
        Group {
          if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
          } else {
            Image(systemName: "photo")
              .foregroundStyle(.secondary)
              .frame(width: CaptureStrip.thumbnailHeight * 1.6)
          }
        }
        .frame(height: CaptureStrip.thumbnailHeight)
        .clipShape(.rect(cornerRadius: Radius.small.points))
        .overlay(RoundedRectangle(cornerRadius: Radius.small.points).strokeBorder(.separator))
      }
      .appButton(.quiet)
      .help("Open Screenshot")
      .accessibilityLabel("Screenshot \(index)")
      .task(id: file) { image = await load(file) }
    }
  }

  /// AppKit's player view: SwiftUI's VideoPlayer aborts at launch without `_AVKit_SwiftUI` loaded.
  private struct CaptureVideo: NSViewRepresentable {
    let file: URL

    func makeNSView(context: Context) -> AVPlayerView {
      let view = AVPlayerView()
      view.controlsStyle = .inline
      view.setAccessibilityLabel("Video")
      return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
      guard (view.player?.currentItem?.asset as? AVURLAsset)?.url != file else { return }
      view.player = AVPlayer(url: file)
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
      view.player?.pause()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AVPlayerView, context: Context) -> CGSize? {
      let width = proposal.width ?? CaptureStrip.thumbnailHeight * 4
      return CGSize(width: width, height: width * 10 / 16)
    }
  }
#endif
