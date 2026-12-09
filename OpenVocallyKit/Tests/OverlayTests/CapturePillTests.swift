#if FEATURE_CAPTURE
  import Foundation
  import OverlayCore
  import Testing

  struct CapturePillTests {
    @Test func recordingVideoOutranksScreenshots() {
      let start = Date(timeIntervalSince1970: 0)
      #expect(CaptureTally.empty.shown == nil)
      #expect(CaptureTally(screenshots: 2).shown == .screenshots(count: 2, last: nil))
      #expect(CaptureTally(screenshots: 2, videoStartedAt: start).shown == .recording(since: start))
    }
  }
#endif
