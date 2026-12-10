#if FEATURE_CAPTURE
  import CoreGraphics
  import Foundation
  @testable import OverlayCore
  import Testing

  struct CaptureVideoTests {
    @Test func aRetinaWindowKeepsItsPixelsInEvenNumbers() {
      let size = CaptureVideo.pixelSize(points: CGSize(width: 801.5, height: 451), scale: 2)
      #expect(size == (1602, 902))
      let odd = CaptureVideo.pixelSize(points: CGSize(width: 333, height: 201), scale: 1)
      #expect(odd == (332, 200))
    }

    @Test func a5KDisplayIsScaledToFit4K() {
      let size = CaptureVideo.pixelSize(points: CGSize(width: 2560, height: 1440), scale: 2)
      #expect(size == (3840, 2160))
    }

    @Test func aPortraitDisplayFitsTurned() {
      let size = CaptureVideo.pixelSize(points: CGSize(width: 1440, height: 2560), scale: 2)
      #expect(size == (2160, 3840))
    }

    @Test func aWideAreaFitsItsLongSide() {
      let size = CaptureVideo.pixelSize(points: CGSize(width: 5120, height: 1000), scale: 1)
      #expect(size == (3840, 750))
    }

    @Test func aFinishWithinTheDeadlineReturnsIt() async throws {
      #expect(try await CaptureVideo.within(.seconds(5)) { 7 } == 7)
    }

    @Test func aFinishThatNeverComesThrowsAtTheDeadline() async {
      let (events, feed) = AsyncStream<Int>.makeStream()
      defer { feed.finish() }
      await #expect(throws: CaptureVideo.DeadlinePassed.self) {
        try await CaptureVideo.within(.milliseconds(50)) {
          for await _ in events {}
          throw CancellationError()
        }
      }
    }

    @Test func thePillStopsCountingWhenTheVideoEnds() {
      let start = Date(timeIntervalSince1970: 100)
      var pill = CapturePillState()
      let items = [CaptureTally.Item(fileName: "a.png"), CaptureTally.Item(fileName: "b.png")]
      pill.capturesChanged(CaptureTally(items: items))
      pill.videoPicked()
      pill.videoStarted(at: start)
      #expect(pill.tally.shown == .recording(since: start))
      pill.videoEnded()
      #expect(pill.tally.shown == .captures(items))
    }

    @Test func aFinishedVideoJoinsTheListAsTheLatestCapture() {
      var pill = CapturePillState()
      let shot = CaptureTally.Item(fileName: "a.png")
      pill.capturesChanged(CaptureTally(items: [shot]))
      pill.videoPicked()
      pill.videoStarted(at: Date(timeIntervalSince1970: 100))
      pill.videoEnded()
      let video = CaptureTally.Item(fileName: "b.mp4", video: .seconds(4))
      pill.capturesChanged(CaptureTally(items: [shot, video]))
      #expect(pill.tally.shown == .captures([shot, video]))
    }

    @Test func thePillHidesAfterTheCapWithNoScreenshots() {
      var pill = CapturePillState()
      pill.videoPicked()
      pill.videoStarted(at: Date(timeIntervalSince1970: 100))
      pill.videoEnded()
      #expect(pill.tally.shown == nil)
    }

    @Test func aStartReportedAfterTheEndIsIgnored() {
      var pill = CapturePillState()
      pill.videoPicked()
      pill.videoEnded()
      pill.videoStarted(at: Date(timeIntervalSince1970: 100))
      #expect(pill.tally.shown == nil)
    }
  }
#endif
