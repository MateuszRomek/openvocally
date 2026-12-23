import DictationCore
import Foundation

/// One saved capture of the running dictation, as the pill lists it.
package struct CaptureItem: Sendable, Equatable, Identifiable {
  /// The bare name inside the captures folder. A row's trash removes the capture by it.
  package let fileName: String
  /// The file, for the thumbnail. nil without a captures folder.
  package let file: URL?
  /// Set for a video: its recorded length.
  package let video: Duration?
  package let source: String?

  package var id: String { fileName }

  package init(fileName: String, file: URL? = nil, video: Duration? = nil, source: String? = nil) {
    self.fileName = fileName
    self.file = file
    self.video = video
    self.source = source
  }
}

extension CaptureItem {
  package init(_ capture: ScreenCapture, in folder: URL?) {
    let video: Duration? =
      switch capture.kind {
      case .screenshot: nil
      case .video(let duration): duration
      }
    self.init(
      fileName: capture.fileName,
      file: folder?.appending(path: capture.fileName, directoryHint: .notDirectory), video: video,
      source: capture.source)
  }
}
