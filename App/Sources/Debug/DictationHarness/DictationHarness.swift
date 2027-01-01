#if DEBUG
  import AppKit
  import AudioCapture
  import Dictation
  import DictationCore
  import EditLearning
  import Models
  import Paste
  import Storage
  import Transcription
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "dictation-harness")

  /// `scripts/latency/dictation-harness.sh`. Launch with `-dictationHarness SCENARIO.json
  /// -harnessOutput PATH -dataFolder DIR` to run the real dictation pipeline, overlay and speech
  /// model on WAV fixtures instead of the microphone. A scenario that names a model loads that one
  /// without changing the active model, and skips the runs when it isn't installed. Each run
  /// presses the shortcut, holds it for the fixture's length and releases it; the paste is
  /// recorded instead of posted. A run with `cancel` is cancelled in that stage. With
  /// `-pasteReceiver PID` the real paste runs instead and posts its Cmd+V to that process
  /// alone, so focus never moves. With `-pasteMode session` the
  /// shipping paste runs: Accessibility and focus checks, then a Cmd+V to the session event tap,
  /// which lands in the frontmost app. Use it only inside a VM. One JSON line per run and a summary
  /// line go to PATH, then the app quits. The hotkeys never start, so no Accessibility grant is
  /// needed, and without `-pasteReceiver` or `-pasteMode session` no key event is posted. With
  /// `-harnessLearns YES` and Accessibility it also learns from edits, which wakes the app in front.
  /// Resumes a continuation with the first answer only.
  @MainActor private final class FirstAnswer {
    private var continuation: CheckedContinuation<Provisioner.Preparation?, Never>?

    init(_ continuation: CheckedContinuation<Provisioner.Preparation?, Never>) {
      self.continuation = continuation
    }

    func give(_ answer: Provisioner.Preparation?) {
      continuation?.resume(returning: answer)
      continuation = nil
    }
  }

  @MainActor enum DictationHarness {
    static var isRequested: Bool {
      UserDefaults.standard.string(forKey: "dictationHarness") != nil
    }

    private static let modelWait = Duration.seconds(180)
    /// How long a run may take past the fixture's own length.
    private static let runWait = Duration.seconds(30)
    /// Lets the overlay hide and the model idle between runs, as between two real dictations.
    private static let gap = Duration.milliseconds(1500)

    private static var results: [DictationRunResult] = []
    private static var output: [String] = []
    private static var feedbackMs: Double?
    private static var shownSession: SessionID?
    private static var phasesSincePress: [DictationPhase] = []
    private static var waiter: Waiter?
    private static var waiterID = 0
    private static var onTranscribing: (() -> Void)?
    /// The paster whose restore the run waits for, so the app never quits while the target
    /// may still read the paste.
    private static var paster: Paster?

    struct Parts {
      let provisioner: Provisioner
      let preferences: ModelPreferences
      let runtime: TranscriptionRuntime
      let history: History
      let feedback: DictationFeedback
      let capture: AudioCapture
      let processor: TextProcessor
      /// Adds a word as a person does on the Vocabulary page.
      let addWord: (DictationScenario.Word) -> Void
      let learning: LearnerSwitch
    }

    private struct Waiter {
      let isDone: (DictationPhase) -> Bool
      let continuation: CheckedContinuation<DictationPhase?, Never>
    }

    private enum Outcome {
      case played
      case skipped(String)
      case failed(String)
    }

    static func run(_ parts: Parts) async {
      let (model, outcome) = await drive(parts)
      var skipped: String?
      var failure: String?
      switch outcome {
      case .played: break
      case .skipped(let reason): skipped = reason
      case .failed(let reason):
        failure = reason
        logger.error("Dictation harness failed: \(reason, privacy: .public)")
      }
      append(
        DictationHarnessSummary(
          model: model?.rawValue, runs: results.count, withText: results.filter { !$0.text.isEmpty }.count,
          matched: results.filter(\.match).count, accessibilityTrusted: AXIsProcessTrusted(),
          skipped: skipped,
          failure: failure))
      if let paster, await !paster.awaitPendingRestore(timeout: Paster.lateReadTimeout + .seconds(1)) {
        logger.error("Dictation harness quit with a restore still pending")
      }
      logger.notice("Dictation harness finished")
      // From a main-actor job, terminate's nested event loop never runs the main-actor shutdown
      // task that answers terminateLater, so the app would never quit. A run loop timer is not one.
      NSApplication.shared.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }

    private static func drive(_ parts: Parts) async -> (ModelID?, Outcome) {
      guard let path = UserDefaults.standard.string(forKey: "dictationHarness") else {
        return (nil, .failed("no scenario"))
      }
      let scenario: DictationScenario
      var fixtures: [String: [Float]] = [:]
      do {
        scenario = try DictationScenario.load(URL(filePath: path))
        for run in scenario.runs where fixtures[run.fixture] == nil {
          fixtures[run.fixture] = try FixtureCapture.samples(of: URL(filePath: run.fixture))
        }
      } catch {
        return (nil, .failed("scenario or fixture unreadable: \(error)"))
      }
      var model = scenario.model ?? parts.preferences.active ?? .preferred
      var prepared = await prepare(model, parts)
      if scenario.model == nil, prepared == .notInstalled, let installed = await installedHosted(parts) {
        (model, prepared) = installed
      }
      switch prepared {
      case nil:
        return (model, .failed("\(model.rawValue) did not install within \(modelWait)"))
      case .ready(let resolved):
        if let failure = await load(resolved, in: parts.runtime) { return (model, .failed(failure)) }
      case .notInstalled where scenario.model != nil:
        return (model, .skipped("\(model.rawValue) is not installed"))
      case .notInstalled:
        return (model, .failed("\(model.rawValue) is not installed; download it in the app first"))
      case .unavailable:
        return (model, .skipped("\(model.rawValue) can't run on this Mac"))
      case .needsLanguage:
        return (model, .failed("\(model.rawValue) has no language; choose one in the app first"))
      case .failed(let error):
        return (model, .failed("\(model.rawValue) did not install: \(error)"))
      }
      await parts.history.open()
      parts.feedback.prepare()
      parts.learning.isAllowed =
        UserDefaults.standard.bool(forKey: "harnessLearns") && AXIsProcessTrusted()

      let fixture = FixtureCapture()
      let recorder = PasteRecorder()
      let (commands, keys) = AsyncStream<StampedCommand>.makeStream()
      let pipeline = DictationPipeline(
        services: await services(parts, commands: commands, fixture: fixture, recorder: recorder))
      let pipelineRun = Task.detached(priority: .userInitiated) { await pipeline.run() }
      let feedback = parts.feedback
      let screenshots = HarnessScreenshots(pipeline: pipeline, pill: feedback.pill)
      let updates = Task {
        for await update in pipeline.updates {
          if update.phase == .transcribing { onTranscribing?() }
          screenshots?.observe(update)
          feedback.show(update)
          parts.learning.dictation(feedback.phase)
          observe(update)
        }
      }
      defer {
        keys.finish()
        pipelineRun.cancel()
        updates.cancel()
      }

      for run in scenario.runs {
        if let word = run.addWord { parts.addWord(word) }
        let samples = fixtures[run.fixture] ?? []
        fixture.load(samples)
        feedbackMs = nil
        let (down, up): (DictationCommand, DictationCommand) =
          run.mode == .pushToTalk ? (.pushToTalkStart, .pushToTalkStop) : (.toggle, .toggle)
        var presser: Task<HostTime, Never>?
        let length = Duration.seconds(Double(samples.count) / FixtureCapture.sampleRate)
        if let stage = run.cancel {
          await playCancelled(
            run, in: stage, length: length, down: down, up: up, keys: keys, recorder: recorder)
          continue
        }
        let phase = await wait(until: isTerminal, within: length + runWait) {
          presser = Task {
            keys.yield(StampedCommand(command: down, at: .now()))
            try? await Task.sleep(for: length)
            let releasedAt = HostTime.now()
            keys.yield(StampedCommand(command: up, at: releasedAt))
            return releasedAt
          }
        }
        let releasedAt = await presser?.value
        let pastes = recorder.take()
        let paste = pastes.last
        let text = paste?.text ?? ""
        let rate = run.expected.map { WordErrorRate.rate(reference: $0, hypothesis: text) }
        let result = DictationRunResult(
          run: results.count + 1, fixture: URL(filePath: run.fixture).lastPathComponent,
          mode: run.mode.rawValue, text: text, expected: run.expected, wordErrorRate: rate,
          match: !text.isEmpty && (rate.map { $0 <= scenario.maxWordErrorRate } ?? true),
          pastes: pastes.count,
          lb01Ms: feedbackMs,
          lb02Ms: paste.flatMap { paste in releasedAt.map { paste.at.milliseconds(since: $0) } },
          failure: phase.flatMap(failure(of:)) ?? (phase == nil ? "timed out" : nil))
        results.append(result)
        append(result)
        if let mode = UserDefaults.standard.string(forKey: "harnessPasteLast") {
          try? await Task.sleep(for: .seconds(1))
          dropCaptures(mode)
          keys.yield(StampedCommand(command: .pasteLast, at: .now()))
          try? await Task.sleep(for: .seconds(6))
        }
        try? await Task.sleep(for: gap)
      }
      return (model, .played)
    }

    private static func playCancelled(
      _ run: DictationScenario.Run, in stage: DictationScenario.CancelStage, length: Duration,
      down: DictationCommand, up: DictationCommand, keys: AsyncStream<StampedCommand>.Continuation,
      recorder: PasteRecorder
    ) async {
      let press = { (command: DictationCommand) in
        _ = keys.yield(StampedCommand(command: command, at: .now()))
      }
      _ = await wait(until: isIdle, within: length + runWait) {
        Task {
          press(down)
          switch stage {
          case .recording:
            try? await Task.sleep(for: length / 2)
            press(.cancel)
            if run.mode == .pushToTalk { press(.pushToTalkStop) }
          case .transcribing:
            onTranscribing = { press(.cancel) }
            try? await Task.sleep(for: length)
            press(up)
          }
        }
      }
      onTranscribing = nil
      try? await Task.sleep(for: gap)
      let latePastes = recorder.take()
      append(
        CancelledRunResult(
          cancelled: stage, fixture: URL(filePath: run.fixture).lastPathComponent, mode: run.mode.rawValue,
          phases: phasesSincePress.map { String(String(describing: $0).prefix { $0 != "(" }) },
          pastes: latePastes.count,
          failure: phasesSincePress.lazy.compactMap(failure(of:)).first))
    }

    /// Deletes capture files before paste-last: drop-one the first by name, drop-all every one.
    private static func dropCaptures(_ mode: String) {
      let folder = CaptureStore.folder(in: AppData.directory)
      let listed = try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
      let files = (listed ?? [])
        .filter { CaptureStore.isCaptureName($0.lastPathComponent) }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
      let doomed = mode == "drop-all" ? files : mode == "drop-one" ? Array(files.prefix(1)) : []
      for file in doomed { try? FileManager.default.removeItem(at: file) }
      logger.notice(
        "Paste-last \(mode, privacy: .public): deleted \(doomed.count, privacy: .public) of \(files.count, privacy: .public) capture files"
      )
    }

    private static func failure(of phase: DictationPhase) -> String? {
      if case .failed(let reason) = phase { return String(describing: reason) }
      return nil
    }

    private static func observe(_ update: DictationUpdate) {
      if let pressedAt = update.pressedAt, update.session != shownSession, update.phase.showsRecording {
        shownSession = update.session
        feedbackMs = HostTime.now().milliseconds(since: pressedAt)
      }
      phasesSincePress.append(update.phase)
      if let waiter, waiter.isDone(update.phase) {
        self.waiter = nil
        waiter.continuation.resume(returning: update.phase)
      }
    }

    private static func isIdle(_ phase: DictationPhase) -> Bool { phase == .idle }

    private static func isTerminal(_ phase: DictationPhase) -> Bool {
      switch phase {
      case .complete, .failed: true
      default: false
      }
    }

    private static func wait(
      until isDone: @escaping (DictationPhase) -> Bool, within limit: Duration, _ trigger: () -> Void
    ) async -> DictationPhase? {
      waiterID += 1
      let id = waiterID
      phasesSincePress = []
      return await withCheckedContinuation { continuation in
        waiter = Waiter(isDone: isDone, continuation: continuation)
        trigger()
        Task {
          try? await Task.sleep(for: limit)
          guard waiterID == id, let waiter else { return }
          self.waiter = nil
          waiter.continuation.resume(returning: nil)
        }
      }
    }

    /// Nil when installing a system model takes longer than `modelWait`. The install is cancelled
    /// but not awaited, so an install that ignores the cancel can't hold the run.
    private static func prepare(_ model: ModelID, _ parts: Parts) async -> Provisioner.Preparation? {
      let provisioner = parts.provisioner
      let preferences = parts.preferences
      let work = Task { await provisioner.prepare(model, preferences: preferences) }
      return await withCheckedContinuation { continuation in
        let answer = FirstAnswer(continuation)
        let deadline = Task {
          try? await Task.sleep(for: modelWait)
          work.cancel()
          answer.give(nil)
        }
        Task {
          answer.give(await work.value)
          deadline.cancel()
        }
      }
    }

    /// With no model named and the stored one missing, the first installed hosted model, as the
    /// app itself falls back at launch. Hosted models only, since preparing one installs nothing.
    private static func installedHosted(_ parts: Parts) async -> (ModelID, Provisioner.Preparation)? {
      for model in [ModelID.preferred] + ModelID.allCases {
        guard case .hosted = model.provider else { continue }
        let prepared = await parts.provisioner.prepare(model, preferences: parts.preferences)
        if case .ready = prepared { return (model, prepared) }
      }
      return nil
    }

    private static func load(_ model: ResolvedModel, in runtime: TranscriptionRuntime) async -> String? {
      await runtime.activate(model)
      let state = await withTaskGroup(of: RuntimeState?.self) { group in
        group.addTask { await runtime.settled() }
        group.addTask {
          try? await Task.sleep(for: modelWait)
          return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
      }
      let name = model.id.rawValue
      switch state {
      case .ready: return nil
      case .failed: return "\(name) failed to load"
      case .notInstalled, .loading: return "\(name) did not load"
      case nil: return "\(name) did not load within \(modelWait)"
      }
    }

    private static func append(_ line: some Encodable) {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      guard let data = try? encoder.encode(line) else { return }
      output.append(String(decoding: data, as: UTF8.self))
      guard let path = UserDefaults.standard.string(forKey: "harnessOutput") else { return }
      do {
        try (output.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
      } catch {
        logger.error("Writing the results failed: \(String(describing: error), privacy: .public)")
      }
    }

    private static func services(
      _ parts: Parts, commands: AsyncStream<StampedCommand>, fixture: FixtureCapture, recorder: PasteRecorder
    ) async -> DictationServices {
      let runtime = parts.runtime
      let history = parts.history
      var services = DictationServices.live(
        commands: commands, phaseDidChange: { _ in }, capture: parts.capture, runtime: runtime,
        paster: Paster(), processor: parts.processor, playCue: { _ in },
        save: { await history.save($0) })
      services.startCapture = { _, _ in
        fixture.start()
        await runtime.warm(listening: { fixture.soFar() })
      }
      services.stopCapture = { _ in fixture.stop() }
      services.cancelCapture = {
        await runtime.coolDown()
        fixture.cancel()
      }
      let receiver = UserDefaults.standard.integer(forKey: "pasteReceiver")
      let sessionPaste = UserDefaults.standard.string(forKey: "pasteMode") == "session"
      var capturePaster: Paster?
      if sessionPaste || receiver > 0 {
        let paster = sessionPaste ? Paster() : Paster(postingTo: pid_t(receiver))
        capturePaster = paster
        Self.paster = paster
        services.paste = { transcript, _ in
          let outcome = await paster.paste(transcript)
          if case .pasted(_, let at) = outcome { recorder.record(transcript.text, at: at) }
          return outcome
        }
      } else {
        services.paste = { transcript, _ in recorder.paste(transcript) }
      }
      services.completeManualPaste = { .ended }
      services.abandonManualPaste = {}
      if HarnessScreenshots.isRequested, let database = history.database {
        _ = await CaptureFeature.install(into: &services, database: database, paster: capturePaster) {
          transcript, captures, outcome in
          let order = captures.map(\.fileName).joined(separator: "\n")
          try? Data(order.utf8).write(to: AppData.directory.appending(path: "paste-order.txt"))
          if case .pasted(_, let at) = outcome { recorder.record(transcript.text, at: at) }
        }
      }
      let learning = parts.learning
      services.onPasted { learning.pasted($0, into: $1) }
      return services
    }
  }
#endif
