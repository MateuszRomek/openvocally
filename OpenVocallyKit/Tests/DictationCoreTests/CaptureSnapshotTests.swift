#if FEATURE_CAPTURE
  import CoreGraphics
  import Testing

  @testable import DictationCore

  struct CaptureSnapshotTests {
    private let frame = CGRect(x: 100, y: 80, width: 800, height: 600)
    private var windows: [CGWindowID: CGRect] { [7: frame, 9: CGRect(x: 0, y: 0, width: 50, height: 50)] }

    @Test func aWindowWhereItWasIsServed() {
      let target = CaptureSelection.Target.window(7)
      #expect(target.isServed(byWindows: windows, displays: [1], liveFrame: frame))
    }

    @Test func aMovedOrResizedWindowIsQueriedAgain() {
      let target = CaptureSelection.Target.window(7)
      let moved = frame.offsetBy(dx: 40, dy: 0)
      let resized = CGRect(origin: frame.origin, size: CGSize(width: 900, height: 600))
      #expect(!target.isServed(byWindows: windows, displays: [1], liveFrame: moved))
      #expect(!target.isServed(byWindows: windows, displays: [1], liveFrame: resized))
    }

    @Test func aWindowGoneOrNeverListedIsQueriedAgain() {
      let gone = CaptureSelection.Target.window(7)
      let unlisted = CaptureSelection.Target.window(8)
      #expect(!gone.isServed(byWindows: windows, displays: [1], liveFrame: nil))
      #expect(!unlisted.isServed(byWindows: windows, displays: [1], liveFrame: frame))
    }

    @Test func anAreaNeedsItsDisplay() {
      let area = CaptureSelection.Target.area(frame, display: 2)
      #expect(!area.isServed(byWindows: windows, displays: [1], liveFrame: nil))
      #expect(area.isServed(byWindows: windows, displays: [1, 2], liveFrame: nil))
    }
  }
#endif
