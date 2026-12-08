#if FEATURE_CAPTURE
  import CoreGraphics
  import Testing

  @testable import DictationCore

  struct CaptureSnapshotTests {
    private let frame = CGRect(x: 100, y: 80, width: 800, height: 600)
    private var windows: [CGWindowID: CGRect] { [7: frame, 9: CGRect(x: 0, y: 0, width: 50, height: 50)] }

    @Test func aWindowWhereItWasIsServed() {
      let target = CaptureSelection.Target.window(7)
      #expect(target.isServed(byWindows: windows, displays: [1], liveFrame: frame, leavingOut: [9]))
    }

    @Test func aMovedOrResizedWindowIsQueriedAgain() {
      let target = CaptureSelection.Target.window(7)
      let moved = frame.offsetBy(dx: 40, dy: 0)
      let resized = CGRect(origin: frame.origin, size: CGSize(width: 900, height: 600))
      #expect(!target.isServed(byWindows: windows, displays: [1], liveFrame: moved, leavingOut: []))
      #expect(!target.isServed(byWindows: windows, displays: [1], liveFrame: resized, leavingOut: []))
    }

    @Test func aWindowGoneOrNeverListedIsQueriedAgain() {
      let gone = CaptureSelection.Target.window(7)
      let unlisted = CaptureSelection.Target.window(8)
      #expect(!gone.isServed(byWindows: windows, displays: [1], liveFrame: nil, leavingOut: []))
      #expect(!unlisted.isServed(byWindows: windows, displays: [1], liveFrame: frame, leavingOut: []))
    }

    @Test func anOwnWindowOpenedAfterTheListingIsQueriedAgain() {
      let display = CaptureSelection.Target.display(1)
      #expect(display.isServed(byWindows: windows, displays: [1], liveFrame: nil, leavingOut: [9]))
      #expect(!display.isServed(byWindows: windows, displays: [1], liveFrame: nil, leavingOut: [9, 12]))
    }

    @Test func anAreaNeedsItsDisplay() {
      let area = CaptureSelection.Target.area(frame, display: 2)
      #expect(!area.isServed(byWindows: windows, displays: [1], liveFrame: nil, leavingOut: []))
      #expect(area.isServed(byWindows: windows, displays: [1, 2], liveFrame: nil, leavingOut: []))
    }
  }
#endif
