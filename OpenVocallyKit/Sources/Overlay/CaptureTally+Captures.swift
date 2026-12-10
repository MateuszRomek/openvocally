#if FEATURE_CAPTURE
  import DictationCore
  import Foundation
  import OverlayCore

  extension CaptureTally {
    /// The pill's tally from a session's saved captures in pick order, screenshots and sealed
    /// videos alike.
    public init(_ captures: [ScreenCapture], in folder: URL?) {
      self.init(
        items: captures.map { capture in
          let video: Duration? =
            switch capture.kind {
            case .screenshot: nil
            case .video(let duration): duration
            }
          return Item(
            fileName: capture.fileName,
            file: folder?.appending(path: capture.fileName, directoryHint: .notDirectory),
            video: video, source: capture.source)
        })
    }
  }
#endif
