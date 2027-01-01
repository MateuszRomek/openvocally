#if FEATURE_LEARN_FROM_EDITS
  import AudioCapture
  import DictationCore
  import Paste
  import Synchronization
  import Testing
  import Transcription

  @testable import Dictation

  /// Which pastes `onPasted` tells of.
  struct PastedDictationTests {
    private static let chat = TargetApp(name: "Chat", bundleIdentifier: "com.example.chat")

    private final class Reports: Sendable {
      struct Report: Equatable {
        let text: String
        let app: TargetApp?
      }
      private let reports = Mutex<[Report]>([])
      var all: [Report] { reports.withLock { $0 } }
      func add(_ text: String, _ app: TargetApp?) {
        reports.withLock { $0.append(Report(text: text, app: app)) }
      }
    }

    /// Dictates "na wersel", with a capture or without, and sends `then` once it ends.
    private func dictate(
      _ outcome: PasteOutcome, withCapture: Bool = false, then last: DictationCommand? = nil
    ) async -> Reports {
      let (commands, keys) = AsyncStream<StampedCommand>.makeStream()
      let reports = Reports()
      var services = DictationServices(
        commands: commands, phaseDidChange: { _ in }, startCapture: { _, _ in }, stopCapture: { _ in [0.1] },
        cancelCapture: {}, transcribe: { _ in " na wersel " },
        processor: TextProcessor { Transcript($0.text + "!") ?? $0 }, paste: { _, _ in outcome },
        completeManualPaste: { .pasted(target: Self.chat) },
        sleep: { if $0 == DictationMachine.manualPasteWindow { try? await Task.sleep(for: .seconds(60)) } })
      if withCapture { services.pasteCaptures = { _, _, _ in outcome } }
      services.screenCaptures = ScreenCaptureSink(
        saveScreenshot: { _ in ScreenCapture(fileName: "1.png", kind: .screenshot, createdAt: 0) },
        discard: { _ in })
      services.onPasted { reports.add($0, $1) }
      let pipeline = DictationPipeline(services: services)
      let run = Task { await pipeline.run() }
      var updates = pipeline.updates.makeAsyncIterator()
      pipeline.send(.toggle)
      let recording = await updates.skip(to: .recording(.toggle))
      if withCapture, let session = recording?.session {
        _ = await pipeline.addScreenshot(to: session, selectedAt: .now()) { _ in .init() }.value
      }
      pipeline.send(.toggle)
      _ = await updates.skip(to: .pasting)
      if let last {
        if last == .pasteLast { _ = await updates.skip(to: .idle) } else { _ = await updates.next() }
        pipeline.send(last)
        if last == .pasteLast { _ = await updates.skip(to: .pasting) }
      }
      _ = await updates.skip(to: .idle)
      run.cancel()
      keys.finish()
      return reports
    }

    private let pasted = PasteOutcome.pasted(target: Self.chat, at: HostTime(ticks: 300))

    @Test(arguments: [false, true])
    func `a pasted dictation is told of once, as it was pasted`(withCapture: Bool) async {
      let reports = await dictate(pasted, withCapture: withCapture)
      #expect(reports.all == [.init(text: "na wersel!", app: Self.chat)])
    }

    @Test func `Paste Last is not told of`() async {
      let reports = await dictate(pasted, then: .pasteLast)
      #expect(reports.all.count == 1)
    }

    @Test func `a failed paste is not told of`() async {
      #expect(await dictate(.failed(.keystrokeFailed)).all == [])
    }

    @Test func `the person's own Command-V is not told of`() async {
      #expect(await dictate(.needsManualPaste, then: .manualPaste).all == [])
    }
  }
#endif
