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
      /// The middle of Add.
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
      case ("settings", _): await showSwitch(model)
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

    /// Opens Settings at the row, and says where its switch is for a real click. The form builds a row when
    /// it scrolls near it.
    private func showSwitch(_ model: AppModel) async {
      model.perform(.settings)
      guard let window = await TranscriptsHarness.mainWindow(model) else { return }
      try? await Task.sleep(for: .seconds(1))
      let form = Self.views(NSScrollView.self, in: window.contentView).max { $0.frame.width < $1.frame.width }
      let app = AXUIElementCreateApplication(getpid())
      for step in 0..<15 {
        form?.contentView.scroll(to: CGPoint(x: 0, y: step * 150))
        try? await Task.sleep(for: .milliseconds(100))
        guard let rect = Self.place(ofSwitch: LearnFromEditsRow.title, in: app) else { continue }
        if Self.fromTop(window.frame)[1] + window.frame.height - rect.maxY > 150 {
          return note(
            Entry(
              event: "settings", rect: [rect.minX, rect.minY, rect.width, rect.height].map { Double($0) }))
        }
      }
      note(Entry(event: "no switch"))
    }

    private static func views<View: NSView>(_ type: View.Type, in view: NSView?) -> [View] {
      guard let view else { return [] }
      return [view as? View].compactMap(\.self) + view.subviews.flatMap { views(type, in: $0) }
    }

    /// Asks as another app would, because SwiftUI names its controls only to Accessibility. macOS answers a
    /// question to the own process on the thread that asks.
    private static func place(ofSwitch title: String, in element: AXUIElement) -> CGRect? {
      func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
      }
      let names = [kAXDescriptionAttribute, kAXTitleAttribute].map { value($0) as? String }
      if value(kAXRoleAttribute) as? String == kAXCheckBoxRole, names.contains(title) {
        var rect = CGRect.zero
        guard let frame = value("AXFrame"), CFGetTypeID(frame) == AXValueGetTypeID(),
          AXValueGetValue(unsafeDowncast(frame, to: AXValue.self), .cgRect, &rect)
        else { return nil }
        return rect
      }
      let children = value(kAXChildrenAttribute) as? [AXUIElement] ?? []
      return children.lazy.compactMap { place(ofSwitch: title, in: $0) }.first
    }

    /// What the app draws, once it is drawn.
    func drew(_ change: OfferChange, on host: WordOfferHost) {
      switch change {
      case .show(let word, heardAs: let heard, at: let spot, answer: _):
        note(Entry(event: "show", word: word, heard: heard, rect: spot.map { Self.fromTop($0.word) }))
        Task {
          // The capsule grows on its way in.
          try? await Task.sleep(for: .milliseconds(600))
          guard let add = host.middle(of: .add) else { return }
          note(Entry(event: "shown", add: Array(Self.fromTop(CGRect(origin: add, size: .zero)).prefix(2))))
        }
      case .move: note(Entry(event: "move"))
      case .check: note(Entry(event: "check"))
      case .hide: note(Entry(event: "hide"))
      }
    }

    private static func fromTop(_ rect: CGRect) -> [Double] {
      let height = NSScreen.screens.first?.frame.height ?? 0
      return [rect.minX, height - rect.maxY, rect.width, rect.height].map { Double($0) }
    }

    private func note(_ entry: Entry) {
      guard let line = try? JSONEncoder().encode(entry) else { return }
      let file = folder.appending(path: "events.jsonl")
      let old = (try? Data(contentsOf: file)) ?? Data()
      try? (old + line + Data("\n".utf8)).write(to: file, options: .atomic)
    }
  }
#endif
