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

    @Test func listsEveryCaptureInPickOrderWithItsFile() {
      let video = ScreenCapture(
        fileName: "v.mp4", kind: .video(duration: .seconds(42)), createdAt: 0, source: "Safari")
      let tally = CaptureTally([shot("a.png"), video, shot("b.png")], in: folder)
      #expect(tally.items.map(\.fileName) == ["a.png", "v.mp4", "b.png"])
      #expect(
        tally.items[1]
          == .init(
            fileName: "v.mp4", file: folder.appending(path: "v.mp4"), video: .seconds(42), source: "Safari"))
      #expect(tally.items[0].video == nil)
    }

    @Test func noCapturesHidesThePill() {
      #expect(CaptureTally([], in: folder) == .empty)
      #expect(CaptureTally([shot("a.png")], in: nil).items.first?.file == nil)
    }
  }
#endif
