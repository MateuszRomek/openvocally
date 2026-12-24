import DictationCore
import Foundation
import Paste
import Synchronization
import Testing

@testable import Dictation

/// A capture store that keeps names in memory.
private final class FakeCaptureStore: Sendable {
  private let state = Mutex(
    (saved: [ScreenCapture](), discarded: [ScreenCapture](), entries: [DictationEntry]()))
  var saved: [ScreenCapture] { state.withLock { $0.saved } }
  var discarded: [ScreenCapture] { state.withLock { $0.discarded } }
  var entries: [DictationEntry] { state.withLock { $0.entries } }

  var sink: ScreenCaptureSink {
    ScreenCaptureSink(
      saveScreenshot: { _ in
        self.state.withLock { state in
          let capture = ScreenCapture(
            fileName: String(format: "20261208-120000-000-%012x.png", state.saved.count + 1),
            kind: .screenshot, createdAt: Int64(state.saved.count))
          state.saved.append(capture)
          return capture
        }
      },
      recordVideo: { record in
        let duration = try await record(URL(filePath: "/dev/null"))
        return self.state.withLock { state in
          let capture = ScreenCapture(
            fileName: String(format: "20261208-120000-000-%012x.mp4", state.saved.count + 1),
            kind: .video(duration: duration), createdAt: Int64(state.saved.count))
          state.saved.append(capture)
          return capture
        }
      },
      discard: { captures in self.state.withLock { $0.discarded += captures } })
  }

  func record(_ entry: DictationEntry) { state.withLock { $0.entries.append(entry) } }
}

struct DictationPipelineScreenshotTests {
  private func pipeline(
    _ store: FakeCaptureStore, sleep: @escaping @Sendable (Duration) async -> Void = { _ in },
    pasteCaptures: (@Sendable (Transcript, [ScreenCapture], PasteKind) async -> PasteOutcome)? = nil
  ) -> DictationPipeline {
    let (commands, _) = AsyncStream<StampedCommand>.makeStream()
    var services = DictationServices(
      commands: commands, phaseDidChange: { _ in }, startCapture: { _, _ in },
      stopCapture: { _ in [0.1, 0.2] }, cancelCapture: {}, transcribe: { _ in "hi" },
      processor: .passThrough, paste: { _, _ in .pasted(target: nil, at: HostTime(ticks: 300)) },
      sleep: sleep, save: { store.record($0) })
    services.screenCaptures = store.sink
    services.pasteCaptures = pasteCaptures
    return DictationPipeline(services: services)
  }

  /// Runs one toggle dictation; `whileRecording` acts during recording and returns the
  /// command that ends it.
  private func dictate(
    _ pipeline: DictationPipeline, whileRecording: (SessionID) async -> DictationCommand
  ) async -> DictationPhase? {
    pipeline.send(.toggle)
    var last: DictationPhase?
    var acted = false
    for await update in pipeline.updates {
      if !acted, update.phase == .recording(.toggle), let session = update.session {
        acted = true
        pipeline.send(await whileRecording(session))
      }
      if case .failed = update.phase { last = update.phase }
      if update.phase == .complete { last = update.phase }
      if update.phase == .idle { break }
    }
    return last
  }

  @Test func `two screenshots are saved with the transcript in order`() async {
    let store = FakeCaptureStore()
    let pipeline = pipeline(store)
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let phase = await dictate(pipeline) { session in
      _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in Data([1]) }.value
      _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in Data([2]) }.value
      return .toggle
    }
    #expect(phase == .complete)
    #expect(store.saved.count == 2)
    #expect(store.entries.map(\.captures) == [store.saved])
    #expect(store.discarded.isEmpty)
  }

  @Test func `the paste gets the screenshots with the text`() async {
    let store = FakeCaptureStore()
    let pasted = Mutex<[(String, [ScreenCapture])]>([])
    let pipeline = pipeline(
      store,
      pasteCaptures: { transcript, captures, _ in
        pasted.withLock { $0.append((transcript.text, captures)) }
        return .pasted(target: nil, at: HostTime(ticks: 300))
      })
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let phase = await dictate(pipeline) { session in
      _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in Data([1]) }.value
      _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in Data([2]) }.value
      return .toggle
    }
    #expect(phase == .complete)
    #expect(pasted.withLock { $0.map(\.0) } == ["hi"])
    #expect(pasted.withLock { $0.map(\.1) } == [store.saved])
  }

  @Test func `a removed screenshot is deleted and not pasted`() async {
    let store = FakeCaptureStore()
    let pasted = Mutex<[[ScreenCapture]]>([])
    let pipeline = pipeline(
      store,
      pasteCaptures: { _, captures, _ in
        pasted.withLock { $0.append(captures) }
        return .pasted(target: nil, at: HostTime(ticks: 300))
      })
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let phase = await dictate(pipeline) { session in
      let first = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in Data([1]) }.value
      _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in Data([2]) }.value
      if let first { pipeline.removeCapture(first.fileName, from: session) }
      return .toggle
    }
    #expect(phase == .complete)
    #expect(store.saved.count == 2)
    #expect(pasted.withLock { $0 } == [[store.saved[1]]])
    #expect(store.discarded == [store.saved[0]])
    #expect(store.entries.map(\.captures) == [[store.saved[1]]])
  }

  @Test func `Esc while recording deletes every screenshot`() async {
    let store = FakeCaptureStore()
    let pipeline = pipeline(store)
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    _ = await dictate(pipeline) { session in
      _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in Data([1]) }.value
      _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in Data([2]) }.value
      return .cancel
    }
    #expect(store.entries.isEmpty)
    #expect(store.discarded == store.saved)
    #expect(store.saved.count == 2)
  }

  @Test func `a screenshot saved after Esc is deleted too`() async {
    let store = FakeCaptureStore()
    let pipeline = pipeline(store)
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let taking = Mutex<Task<ScreenCapture?, Never>?>(nil)
    let gate = Gate()
    _ = await dictate(pipeline) { session in
      taking.withLock {
        $0 = pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in
          await gate.wait()
          return Data([1])
        }
      }
      return .cancel
    }
    gate.open()
    _ = await taking.withLock { $0 }?.value
    for _ in 0..<100 where store.discarded.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(store.entries.isEmpty)
    #expect(store.discarded.count == 1)
    #expect(store.discarded == store.saved)
  }

  @Test func `a failed screenshot leaves the dictation alone`() async {
    struct Denied: Error {}
    let store = FakeCaptureStore()
    let pipeline = pipeline(store)
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let phase = await dictate(pipeline) { session in
      _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in throw Denied() }.value
      return .toggle
    }
    #expect(phase == .complete)
    #expect(store.entries.map(\.captures) == [[]])
  }

  @Test func `a screenshot picked right before the stop is saved with the transcript`() async {
    let store = FakeCaptureStore()
    let pipeline = pipeline(store) { try? await Task.sleep(for: $0) }
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let phase = await dictate(pipeline) { session in
      pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in
        try? await Task.sleep(for: .milliseconds(150))
        return Data([1])
      }
      return .toggle
    }
    #expect(phase == .complete)
    #expect(store.saved.count == 1)
    #expect(store.entries.map(\.captures) == [store.saved])
    #expect(store.discarded.isEmpty)
  }

  /// Records until `stop` opens, like a recorder the dictation's stop ends.
  private func video(_ pipeline: DictationPipeline, _ session: SessionID, until stop: Gate)
    -> Task<ScreenCapture?, Never>
  {
    pipeline.addVideo(to: session) { _ in
      await stop.wait()
      return .seconds(2)
    }
  }

  @Test func `a video recorded until the stop is saved with the transcript`() async {
    let store = FakeCaptureStore()
    let pipeline = pipeline(store) { try? await Task.sleep(for: $0) }
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let stop = Gate()
    let phase = await dictate(pipeline) { session in
      _ = video(pipeline, session, until: stop)
      Task {
        try? await Task.sleep(for: .milliseconds(100))
        stop.open()
      }
      return .toggle
    }
    #expect(phase == .complete)
    #expect(store.saved.map(\.kind) == [.video(duration: .seconds(2))])
    #expect(store.entries.map(\.captures) == [store.saved])
    #expect(store.discarded.isEmpty)
  }

  @Test func `a video that reaches its cap keeps the dictation going`() async {
    let store = FakeCaptureStore()
    let pipeline = pipeline(store)
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let phase = await dictate(pipeline) { session in
      let capped = pipeline.addVideo(to: session) { _ in .seconds(300) }
      _ = await capped.value
      return .toggle
    }
    #expect(phase == .complete)
    #expect(store.entries.map(\.captures) == [store.saved])
    #expect(store.saved.map(\.kind) == [.video(duration: .seconds(300))])
  }

  @Test func `Esc while a video records deletes it`() async {
    let store = FakeCaptureStore()
    let pipeline = pipeline(store)
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let stop = Gate()
    let recording = Mutex<Task<ScreenCapture?, Never>?>(nil)
    _ = await dictate(pipeline) { session in
      recording.withLock { $0 = video(pipeline, session, until: stop) }
      return .cancel
    }
    stop.open()
    _ = await recording.withLock { $0 }?.value
    for _ in 0..<100 where store.discarded.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(store.entries.isEmpty)
    #expect(store.saved.count == 1)
    #expect(store.discarded == store.saved)
  }

  @Test func `a failed video leaves the dictation alone`() async {
    struct Denied: Error {}
    let store = FakeCaptureStore()
    let pipeline = pipeline(store)
    let runner = Task { await pipeline.run() }
    defer { runner.cancel() }
    let phase = await dictate(pipeline) { session in
      _ = await pipeline.addVideo(to: session) { _ in throw Denied() }.value
      return .toggle
    }
    #expect(phase == .complete)
    #expect(store.entries.map(\.captures) == [[]])
    #expect(store.saved.isEmpty)
  }
}
