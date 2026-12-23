import Synchronization
import Testing

@testable import OverlayCore

/// The red on the pill ends with `onEnd`, so its order against the file and the stream is what counts.
struct CaptureVideoRunTests {
  private struct Broken: Error {}

  /// Notes what happens in order. The stream reports a finished file only once it was told to stop.
  private final class Log: Sendable {
    private let entries = Mutex<[String]>([])
    var all: [String] { entries.withLock { $0 } }
    func note(_ entry: String) { entries.withLock { $0.append(entry) } }

    func seal(_ run: CaptureVideoRun, finishes: Bool = true) async throws {
      try await run.untilSealed(
        deadline: .seconds(1), onStart: { note("started") },
        stopCapture: {
          note("stream stopped")
          if finishes { run.hear(.finished) }
        })
      note("sealed")
    }
  }

  private func run(_ log: Log) -> CaptureVideoRun { CaptureVideoRun { log.note("ended") } }

  @Test func `a stop ends the video before its file is sealed`() async throws {
    let log = Log()
    let run = run(log)
    run.hear(.started)
    run.stop()
    #expect(log.all == ["ended"])
    #expect(run.stoppedAt != nil)
    try await log.seal(run)
    #expect(log.all.first == "ended")
    #expect(log.all.last == "sealed")
  }

  @Test func `a discard ends the video at once and throws its file away`() async {
    let log = Log()
    let run = run(log)
    run.hear(.started)
    run.discard()
    #expect(log.all == ["ended"])
    await #expect(throws: CaptureVideoRun.Discarded.self) { try await log.seal(run) }
  }

  @Test func `a file that macOS finished ends the video before the stream stops`() async throws {
    let log = Log()
    let run = run(log)
    run.hear(.started)
    #expect(log.all.isEmpty)
    run.hear(.finished)
    try await log.seal(run, finishes: false)
    #expect(log.all == ["ended", "started", "stream stopped", "sealed"])
    #expect(run.stoppedAt == nil)
  }

  @Test func `a failure ends the video before the stream stops`() async {
    let log = Log()
    let run = run(log)
    run.hear(.started)
    run.hear(.failed(Broken()))
    await #expect(throws: Broken.self) { try await log.seal(run) }
    #expect(log.all.first == "ended")
  }
}
