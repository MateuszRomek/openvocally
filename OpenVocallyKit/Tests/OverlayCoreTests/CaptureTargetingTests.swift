#if FEATURE_CAPTURE
  import CoreGraphics
  import DictationCore
  import OverlayCore
  import Testing

  private let main = CGRect(x: 0, y: 0, width: 3440, height: 1440)
  private let side = CGRect(x: 3440, y: 0, width: 1920, height: 1080)
  private let front = CaptureWindow(id: 7, frame: CGRect(x: 100, y: 100, width: 400, height: 300))
  private let back = CaptureWindow(id: 9, frame: CGRect(x: 50, y: 50, width: 1000, height: 800))
  private let targeting = CaptureTargeting(windows: [front, back], displays: [(1, main), (2, side)])

  struct CaptureTargetingTests {
    @Test func cycleGoesScreenshotVideoHidden() {
      #expect(CaptureStep.hidden.next == .shown(.screenshot))
      #expect(CaptureStep.shown(.screenshot).next == .shown(.video))
      #expect(CaptureStep.shown(.video).next == .hidden)
    }

    @Test func hoverRingsTheFrontmostWindow() {
      #expect(targeting.window(at: CGPoint(x: 200, y: 200)) == front)
      #expect(targeting.window(at: CGPoint(x: 900, y: 700)) == back)
      #expect(targeting.window(at: CGPoint(x: 2000, y: 1200)) == nil)
    }

    @Test func clickOnAWindowTakesIt() {
      let point = CGPoint(x: 200, y: 200)
      #expect(
        targeting.selection(from: point, to: CGPoint(x: 202, y: 201), mode: .screenshot)
          == CaptureSelection(mode: .screenshot, target: .window(7)))
    }

    @Test func clickOnTheDesktopTakesThatDisplay() {
      let point = CGPoint(x: 4000, y: 500)
      #expect(
        targeting.selection(from: point, to: point, mode: .video)
          == CaptureSelection(mode: .video, target: .display(2)))
    }

    @Test func dragTakesTheAreaClippedToItsDisplay() {
      #expect(
        targeting.selection(from: CGPoint(x: 3000, y: 900), to: CGPoint(x: 2800, y: 1000), mode: .screenshot)
          == CaptureSelection(
            mode: .screenshot, target: .area(CGRect(x: 2800, y: 900, width: 200, height: 100), display: 1)))
      let clipped = targeting.selection(
        from: CGPoint(x: 3300, y: 100), to: CGPoint(x: 3600, y: 200), mode: .video)
      #expect(
        clipped
          == CaptureSelection(
            mode: .video, target: .area(CGRect(x: 3300, y: 100, width: 140, height: 100), display: 1)))
    }

    @Test func pressOutsideEveryDisplayTakesNothing() {
      #expect(targeting.selection(from: CGPoint(x: -10, y: -10), to: .zero, mode: .screenshot) == nil)
    }
  }
#endif
