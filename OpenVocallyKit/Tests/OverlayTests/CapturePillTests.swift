#if FEATURE_CAPTURE
  import Foundation
  import OverlayCore
  import Testing

  struct CapturePillTests {
    @Test func recordingVideoOutranksTheCaptures() {
      let start = Date(timeIntervalSince1970: 0)
      let items = [
        CaptureTally.Item(fileName: "a.png"), CaptureTally.Item(fileName: "b.mp4", video: .seconds(3)),
      ]
      #expect(CaptureTally.empty.shown == nil)
      #expect(CaptureTally(items: items).shown == .captures(items))
      #expect(CaptureTally(items: items, videoStartedAt: start).shown == .recording(since: start))
    }
  }
#endif
