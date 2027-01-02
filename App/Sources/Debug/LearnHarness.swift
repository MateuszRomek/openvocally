#if DEBUG
  import AppKit
  import Dictation
  import DictationCore
  import EditLearning
  import Overlay
  import Synchronization
  import Transcription

  /// `scripts/vm/scenarios/learn-edits.sh`. Launch with `-learnHarness DIR` to dictate on the commands that
  /// the script appends to `DIR/commands`. A WAV file or a given text stands in for the voice, and all the
  /// rest is the app. `DIR/events.jsonl` says what came of it. It pastes into the app in front and reads that
  /// field, so it runs only in a VM.
  @MainActor final class LearnHarness {
    private struct Entry: Encodable {
      var event: String
      var word: String?
      var heard: String?
      /// From the top left of the main display, as a web page and a VNC client count.
      var rect: [Double]?
      /// The middle of the word in the offer, and of Add.
      var edit: [Double]?
      var add: [Double]?
      var milliseconds: Double?
    }

    static let current = UserDefaults.standard.string(forKey: "learnHarness").flatMap { path in
      isInVM ? LearnHarness(folder: URL(filePath: path, directoryHint: .isDirectory)) : nil
    }

    private static var isInVM: Bool {
      var isGuest: Int32 = 0
      var size = MemoryLayout.size(ofValue: isGuest)
      return sysctlbyname("kern.hv_vmm_present", &isGuest, &size, nil, 0) == 0 && isGuest == 1
    }

    private let folder: URL
    private let voice = FixtureCapture()
    /// What the model is to have heard. Nil leaves it to the model.
    private let heard = Mutex<String?>(nil)
    private var host: WordOfferHost?

    private init(folder: URL) { self.folder = folder }

    /// Puts the WAV file or the given text in place of the microphone.
    func takeVoice(in services: inout DictationServices) {
      let transcribe = services.transcribe
      services.startCapture = { [voice] _, _ in voice.start() }
      services.stopCapture = { [voice] _ in voice.stop() }
      services.cancelCapture = { [voice] in voice.cancel() }
      services.transcribe = { samples throws(TranscriptionError) in
        if let heard = self.heard.withLock({ $0 }) { return heard }
        return try await transcribe(samples)
      }
    }

    func run(_ model: AppModel, _ pipeline: DictationPipeline) async {
      while model.models.status != .ok { try? await Task.sleep(for: .milliseconds(100)) }
      var done = 0
      note(Entry(event: "ready"))
      while !Task.isCancelled {
        let commands = (try? String(contentsOf: folder.appending(path: "commands"), encoding: .utf8)) ?? ""
        for command in commands.split(separator: "\n").dropFirst(done) {
          done += 1
          await run(String(command), model, pipeline)
        }
        try? await Task.sleep(for: .milliseconds(20))
      }
    }

    private func run(_ command: String, _ model: AppModel, _ pipeline: DictationPipeline) async {
      let parts = command.split(separator: " ", maxSplits: 1).map(String.init)
      switch (parts[0], parts.last) {
      case ("say", let text?):
        heard.withLock { $0 = text }
        await dictate([Float](repeating: 0.1, count: 8_000), model, pipeline)
      case ("dictate", let file?):
        heard.withLock { $0 = nil }
        guard let samples = try? FixtureCapture.samples(of: URL(filePath: file)) else {
          return note(Entry(event: "no WAV file"))
        }
        await dictate(samples, model, pipeline)
      case ("on", _): model.learning.isOn = true
      case ("off", _):
        let start = HostTime.now()
        await model.learning.stop()
        note(Entry(event: "stopped", milliseconds: HostTime.now().milliseconds(since: start)))
      case ("settings", _): model.perform(.settings)
      case ("typed", _): notePlace("typed")
      case ("quit", _):
        // As in `DictationHarness`: from a main-actor job the shutdown would never run.
        NSApplication.shared.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
      default: note(Entry(event: command))
      }
    }

    private func dictate(_ samples: [Float], _ model: AppModel, _ pipeline: DictationPipeline) async {
      voice.load(samples)
      pipeline.send(.pushToTalkStart)
      try? await Task.sleep(for: .seconds(Double(samples.count) / FixtureCapture.sampleRate))
      pipeline.send(.pushToTalkStop)
      while model.feedback.phase != .idle { try? await Task.sleep(for: .milliseconds(20)) }
      note(Entry(event: "dictated"))
    }

    /// What the app draws, once it is drawn.
    func drew(_ change: OfferChange, on host: WordOfferHost) {
      self.host = host
      switch change {
      case .show(let word, heardAs: let heard, at: let spot, answer: _):
        note(Entry(event: "show", word: word, heard: heard, rect: spot.map { Self.fromTop($0.word) }))
        Task {
          // The capsule grows on its way in.
          try? await Task.sleep(for: .milliseconds(600))
          notePlace("shown")
        }
      case .move: note(Entry(event: "move"))
      case .check: note(Entry(event: "check"))
      case .hide: note(Entry(event: "hide"))
      }
    }

    private func notePlace(_ event: String) {
      guard let edit = host?.middle(of: .word), let add = host?.middle(of: .add) else { return }
      note(Entry(event: event, edit: Self.fromTop(edit), add: Self.fromTop(add)))
    }

    private static func fromTop(_ rect: CGRect) -> [Double] {
      let height = NSScreen.screens.first?.frame.height ?? 0
      return [rect.minX, height - rect.maxY, rect.width, rect.height].map { Double($0) }
    }

    private static func fromTop(_ point: CGPoint) -> [Double] {
      Array(fromTop(CGRect(origin: point, size: .zero)).prefix(2))
    }

    private func note(_ entry: Entry) {
      guard let line = try? JSONEncoder().encode(entry) else { return }
      let file = folder.appending(path: "events.jsonl")
      let old = (try? Data(contentsOf: file)) ?? Data()
      try? (old + line + Data("\n".utf8)).write(to: file, options: .atomic)
    }
  }
#endif
