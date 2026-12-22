import CoreGraphics
import Foundation
import Testing

@testable import OverlayCore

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

  @Test func aStopFromTheMenuBarKeepsTheVideo() async throws {
    let recording = FakeRecording([.started, .finished])
    try await recording.run()
    #expect(recording.stops == 1)
  }

  @Test func ourStopWaitsForTheFileToFinish() async throws {
    let recording = FakeRecording([.started, .stop], onStop: { $0.yield(.finished) })
    try await recording.run()
    #expect(recording.stops == 1)
  }

  @Test func ourStopWithNoFinishedFileFails() async {
    let recording = FakeRecording([.started, .stop])
    await #expect(throws: CaptureVideo.DeadlinePassed.self) { try await recording.run() }
  }

  @Test func aStopBeforeTheFirstFrameFails() async {
    let recording = FakeRecording([.stop], onStop: { $0.yield(.finished) })
    await #expect(throws: CaptureVideo.StoppedBeforeFirstFrame.self) {
      try await recording.run()
    }
  }

  @Test func aFailedRecordingStopsTheStreamAndFails() async {
    let recording = FakeRecording([.started, .failed(Broken()), .finished])
    await #expect(throws: Broken.self) { try await recording.run() }
    #expect(recording.stops == 1)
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

private struct Broken: Error {}

private final class FakeRecording {
  typealias Feed = AsyncStream<CaptureVideo.Event>.Continuation
  private let events: AsyncStream<CaptureVideo.Event>
  private let feed: Feed
  private let onStop: (Feed) -> Void
  private(set) var stops = 0

  init(_ script: [CaptureVideo.Event], onStop: @escaping (Feed) -> Void = { _ in }) {
    (events, feed) = AsyncStream.makeStream()
    self.onStop = onStop
    for event in script { feed.yield(event) }
  }

  func run() async throws {
    let hangGuard = Task { [feed] in
      try await Task.sleep(for: .milliseconds(200))
      feed.yield(.stop)
    }
    defer { hangGuard.cancel() }
    try await CaptureVideo.untilFinished(
      events, deadline: .milliseconds(100), onStart: {},
      stopCapture: {
        stops += 1
        onStop(feed)
      })
  }
}
