import AppKit
import DesignSystem
import OverlayCore

/// The images of the captures in the drop's list, loaded as each capture arrives, so the list opens
/// with them.
@MainActor @Observable final class PillThumbnails {
  /// By capture file name. A removed capture keeps its image, because its row still fades out.
  private(set) var images: [String: NSImage] = [:]
  @ObservationIgnored private var loads: [String: Task<Void, Never>] = [:]

  func load(_ captures: [CaptureItem]) {
    guard !captures.isEmpty else { return }
    let names = Set(captures.map(\.fileName))
    if !images.isEmpty, names.isDisjoint(with: images.keys) { images = [:] }
    for capture in captures where images[capture.fileName] == nil && loads[capture.fileName] == nil {
      guard let file = capture.file else { continue }
      loads[capture.fileName] = Task { [weak self] in
        let image = await CaptureThumbnail.load(
          file: file, isVideo: capture.video != nil, maxPixels: CaptureDropList.thumbnailPixels)
        guard !Task.isCancelled, let self, let image else { return }
        images[capture.fileName] = NSImage(cgImage: image, size: .zero)
      }
    }
  }

  /// A load that ends after the release would change a pill that stands still.
  func stop() {
    guard !loads.isEmpty else { return }
    for load in loads.values { load.cancel() }
    loads = [:]
  }

  func clear() {
    stop()
    if !images.isEmpty { images = [:] }
  }
}
