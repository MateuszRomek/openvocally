#if FEATURE_CAPTURE
  import DictationCore
  import Foundation
  import OverlayCore
  import Testing

  @testable import Overlay

  struct CaptureTallyFeedTests {
    private let folder = URL(filePath: "/captures", directoryHint: .isDirectory)

    private func shot(_ name: String) -> ScreenCapture {
      ScreenCapture(fileName: name, kind: .screenshot, createdAt: 0)
    }

    @Test func countsScreenshotsAndPointsAtTheLastPick() {
      let tally = CaptureTally([shot("a.png"), shot("b.png")], in: folder)
      #expect(tally.screenshots == 2)
      #expect(tally.lastScreenshot == folder.appending(path: "b.png"))
    }

    @Test func leavesVideosOut() {
      let video = ScreenCapture(fileName: "v.mov", kind: .video(duration: .seconds(1)), createdAt: 0)
      let tally = CaptureTally([shot("a.png"), video], in: folder)
      #expect(tally == CaptureTally(screenshots: 1, lastScreenshot: folder.appending(path: "a.png")))
    }

    @Test func noCapturesHidesThePill() {
      #expect(CaptureTally([], in: folder) == .empty)
      #expect(CaptureTally([shot("a.png")], in: nil).lastScreenshot == nil)
    }
  }
#endif
