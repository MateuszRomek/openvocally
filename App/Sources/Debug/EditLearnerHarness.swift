#if DEBUG
  import AppKit
  import DictationCore
  import EditLearning
  import Overlay
  import Vocabulary

  /// `scripts/vm/scenarios/learn-edits.sh`. Launch with `-editLearner DIR` to run an `EditLearner` on the
  /// commands that the script appends to `DIR/commands`, with offers on the real overlay. `DIR/events.jsonl`
  /// says what came of them. It pastes into the app in front and reads that field, so it runs only in a VM.
  @MainActor final class EditLearnerHarness {
    private struct Entry: Encodable {
      var event: String
      var word: String?
      var heard: String?
      /// From the top left of the main display, as a web page counts.
      var rect: [Double]?
      var caret: [Double]?
      var milliseconds: Double?
    }

    static var isRequested: Bool { UserDefaults.standard.string(forKey: "editLearner") != nil && isInVM }

    private static var isInVM: Bool {
      var isGuest: Int32 = 0
      var size = MemoryLayout.size(ofValue: isGuest)
      return sysctlbyname("kern.hv_vmm_present", &isGuest, &size, nil, 0) == 0 && isGuest == 1
    }

    private let folder: URL
    private let host: WordOfferHost
    private var learner: EditLearner?
    private var drawing: Task<Void, Never>?

    init?(_ pill: PillHost?) {
      guard let path = UserDefaults.standard.string(forKey: "editLearner"), let pill else { return nil }
      folder = URL(filePath: path, directoryHint: .isDirectory)
      host = WordOfferHost(pill: pill)
    }

    func run() async {
      var done = 0
      note(Entry(event: AXIsProcessTrusted() ? "ready" : "no Accessibility"))
      while !Task.isCancelled {
        let commands = (try? String(contentsOf: folder.appending(path: "commands"), encoding: .utf8)) ?? ""
        for command in commands.split(separator: "\n").dropFirst(done) {
          done += 1
          await run(String(command))
        }
        try? await Task.sleep(for: .milliseconds(20))
      }
    }

    private func run(_ command: String) async {
      let parts = command.split(separator: " ", maxSplits: 1)
      switch parts.first {
      case "start": await start()
      case "dictate": dictate()
      case "paste": paste(parts.count > 1 ? String(parts[1]) : "")
      case "add": host.click(.add)
      case "stop": await stop()
      case "quit":
        await stop()
        NSApplication.shared.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
      default: note(Entry(event: command))
      }
    }

    private func start() async {
      let words = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
      let vocabulary = VocabularyStore(file: VocabularyFile(folder: words))
      await vocabulary.load()
      let learner = EditLearner(vocabulary: vocabulary)
      self.learner = learner
      drawing = Task {
        for await change in learner.changes { draw(change) }
        note(Entry(event: "end", word: vocabulary.words.map(\.term).joined(separator: " ")))
      }
    }

    private func draw(_ change: OfferChange) {
      switch change {
      case .show(let word, heardAs: let heard, at: let spot, let answer):
        host.onAnswer = answer
        host.show(word, heardAs: heard, at: spot)
        note(
          Entry(
            event: "show", word: word, heard: heard, rect: spot.map { Self.fromTop($0.word) },
            caret: spot?.caret.map(Self.fromTop)))
      case .move(to: let spot):
        host.move(to: spot)
        note(Entry(event: "move", rect: Self.fromTop(spot.word)))
      case .check:
        host.check()
        note(Entry(event: "check"))
      case .hide(let atOnce):
        host.hide(atOnce: atOnce)
        note(Entry(event: "hide"))
      }
    }

    private func dictate() {
      learner?.dictation(isActive: true)
      learner?.dictation(isActive: false)
    }

    /// Leaves the text on the clipboard. `Paster` puts the old one back, and Safari in the guest reads it
    /// too late for that.
    private func paste(_ text: String) {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(text, forType: .string)
      let app = NSWorkspace.shared.frontmostApplication
      for isDown in [true, false] {
        let key = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: isDown)
        key?.flags = .maskCommand
        key?.post(tap: .cgSessionEventTap)
      }
      learner?.pasted(
        text, into: TargetApp(name: app?.localizedName, bundleIdentifier: app?.bundleIdentifier))
    }

    private func stop() async {
      let start = HostTime.now()
      await learner?.stop()
      note(Entry(event: "stopped", milliseconds: HostTime.now().milliseconds(since: start)))
      await drawing?.value
      learner = nil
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
