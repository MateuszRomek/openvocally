#if FEATURE_CAPTURE
  import DictationCore
  import Foundation
  import OverlayCore

  extension CaptureTally {
    /// The pill's tally from a session's saved captures in pick order. Videos are left to the
    /// recorder's feed.
    public init(_ captures: [ScreenCapture], in folder: URL?) {
      let screenshots = captures.filter { $0.kind == .screenshot }
      self.init(
        screenshots: screenshots.count,
        lastScreenshot: screenshots.last.flatMap { last in
          folder?.appending(path: last.fileName, directoryHint: .notDirectory)
        })
    }
  }
#endif
