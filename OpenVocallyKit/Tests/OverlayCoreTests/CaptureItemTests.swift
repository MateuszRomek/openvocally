import DictationCore
import Foundation
import OverlayCore
import Testing

struct CaptureItemTests {
  @Test func `a capture is listed with its file, its source and a video's length`() {
    let folder = URL(filePath: "/captures", directoryHint: .isDirectory)
    let video = ScreenCapture(
      fileName: "v.mp4", kind: .video(duration: .seconds(42)), createdAt: 0, source: "Safari")
    #expect(
      CaptureItem(video, in: folder)
        == CaptureItem(
          fileName: "v.mp4", file: folder.appending(path: "v.mp4"), video: .seconds(42), source: "Safari"))
    let shot = ScreenCapture(fileName: "a.png", kind: .screenshot, createdAt: 0)
    #expect(CaptureItem(shot, in: nil) == CaptureItem(fileName: "a.png"))
  }
}
