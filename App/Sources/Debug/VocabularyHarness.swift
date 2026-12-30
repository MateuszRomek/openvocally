#if FEATURE_VOCABULARY
  import AppKit
  import DictationCore
  import ObjectiveC
  import Vocabulary
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary-harness")

  /// `scripts/vocabulary/page-shots.sh`. Launch with `-vocabularyHarness DIR -dataFolder DIR` to walk
  /// the Vocabulary page through its states. The window gets clicks and keys as events that this
  /// process makes for itself, so the user's mouse, keyboard and focus stay alone. Each state waits
  /// until the script has captured it, and `checks.txt` says what each action did.
  @MainActor enum VocabularyHarness {
    static var isRequested: Bool { UserDefaults.standard.string(forKey: "vocabularyHarness") != nil }

    private static let words: [(term: String, soundsLike: [String], always: Bool)] = [
      ("Claude", ["klod"], false), ("Cursor", ["kursor"], true), ("Figma", [], false),
      ("GitHub", ["githab"], false), ("Kubernetes", [], false), ("Notion", [], false),
      ("PostgreSQL", ["post gres"], false), ("Supabase", ["super base"], false), ("Tailwind", [], false),
      ("TypeScript", [], false), ("useState", [], false), ("Vercel", ["wersel"], false),
    ]
    private static let heard = "Deploy it to wersel and fix the use state bug."

    private static var checks: [String] = []

    static func run(_ model: AppModel) async {
      guard let path = UserDefaults.standard.string(forKey: "vocabularyHarness") else { return }
      let folder = URL(filePath: path, directoryHint: .isDirectory)
      let page = model.vocabulary
      // macOS remembers the size this walk gives the window, and the user's Dev app must not open in it.
      let layout = UserDefaults.standard.dictionaryRepresentation().filter {
        $0.key.hasPrefix("NS") && $0.key.contains(" main")
      }
      await page.store.load()
      model.screen = .vocabulary
      if let window = await TranscriptsHarness.mainWindow(model) {
        find(NSSplitView.self, in: window) { _ in true }?.autosaveName = nil
        looksActive(window)
        await walk(model, page, window, folder)
        window.close()
      } else {
        checks.append("FAIL no window")
      }
      await page.store.finish()
      try? (checks.joined(separator: "\n") + "\n").write(
        to: folder.appending(path: "checks.txt"), atomically: true, encoding: .utf8)
      for (setting, frame) in layout {
        UserDefaults.standard.set(frame, forKey: setting)
      }
      logger.notice("Vocabulary harness finished")
      NSApplication.shared.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }

    private static func walk(_ model: AppModel, _ page: VocabularyPage, _ window: NSWindow, _ folder: URL)
      async
    {
      let store = page.store
      if case .unreadable = store.state {
        await shot("unreadable", window, folder)
        await store.startOver()
        await shot("started-over", window, folder)
        return
      }
      if store.words.count > 100 {
        await crowd(model, page, window, folder)
        return
      }
      if store.words.isEmpty {
        await shot("empty", window, folder)
        await addAsAPerson(page, window, folder)
      } else {
        check("the words survived the relaunch", store.words.count == words.count)
        await shot("relaunched", window, folder)
        return
      }

      check(
        "a dictation has the words",
        await dictate(heard, model) == "Deploy it to Vercel and fix the useState bug.")
      await walkTheWords(page, window, folder)

      page.query = "ver"
      await settle()
      check("search finds a word", page.words.map(\.term) == ["Vercel"])
      await shot("search", window, folder)
      page.query = ""

      store.isOn = false
      await store.finish()
      check("off, a dictation stays as it was heard", await dictate(heard, model) == heard)
      await settle()
      await shot("off", window, folder)
      store.isOn = true
      await store.finish()
      check("on again, it is corrected", await dictate("na wersel", model) == "na Vercel")
    }

    /// Many words: how long the page takes to open, and what it looks like in the narrowest window.
    private static func crowd(
      _ model: AppModel, _ page: VocabularyPage, _ window: NSWindow, _ folder: URL
    ) async {
      for _ in 0..<5 {
        model.screen = .home
        await settle()
        let start = ContinuousClock.now
        model.screen = .vocabulary
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let time = (ContinuousClock.now - start) / .milliseconds(1)
        checks.append("\(page.store.words.count) words open in \(Int(time)) ms")
        await settle()
      }
      page.openWord = page.store.words.last?.id
      await settle()
      await shot("last-word", window, folder)
      page.openWord = nil
      await loseAndRetry(page, window, folder)
      window.setContentSize(NSSize(width: 768, height: 550))
      await shot("crowd", window, folder)
    }

    /// A locked file stands in for a disk that refuses the write.
    private static func loseAndRetry(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      let path = page.store.fileURL.path(percentEncoded: false)
      try? FileManager.default.setAttributes([.immutable: true], ofItemAtPath: path)
      page.store.add("Linear")
      await page.store.finish()
      check("a change that can't be written says so", !page.store.isSaved)
      await shot("unsaved", window, folder)
      try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path)
      page.store.save()
      await page.store.finish()
      check("a retry saves it", page.store.isSaved)
    }

    private static func walkTheWords(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      func open() -> String? { page.store.words.first { $0.id == page.openWord }?.term }
      func press(_ key: Key) async {
        if let event = keyDown(key.characters, code: key.code) { window.sendEvent(event) }
        await settle()
      }
      guard let content = window.contentView else { return }
      // Down the middle of the page, the first word is the first thing that opens.
      for y in stride(from: 120, to: content.bounds.height, by: 20) where page.openWord == nil {
        let point = NSPoint(x: 550, y: content.isFlipped ? y : content.bounds.height - y)
        await mouse(in: window, at: content.convert(point, to: nil))
        await settle()
      }
      check("a click opens a word", open() == "Claude")
      await press(.escape)
      check("Escape closes it", open() == nil)
      await press(.down)
      await press(.enter)
      check("Down and Return open the next word", open() == "Cursor")
      await shot("open", window, folder)
      await press(.enter)
      await press(.down)
      await press(.delete)
      check("Delete deletes the word", !page.store.words.contains { $0.term == "Figma" })
      window.undoManager?.undo()
      await settle()
      check("Undo brings it back", page.store.words.contains { $0.term == "Figma" })
      if let field = newWordField(in: window) { await click(field, at: NSPoint(x: 20, y: field.bounds.midY)) }
      await settle()
      await press(.down)
      await press(.enter)
      check("Down from the new word goes to the first word", open() == "Claude")
      page.openWord = nil
    }

    private static func newWordField(in window: NSWindow) -> NSTextField? {
      find(NSTextField.self, in: window) { $0.placeholderString?.hasPrefix("Add a word") == true }
    }

    private static func addAsAPerson(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      guard let field = newWordField(in: window) else {
        checks.append("FAIL no field for a new word")
        return
      }
      await click(field, at: NSPoint(x: 20, y: field.bounds.midY))
      await settle()
      for term in ["Vercel", "Figma"] {
        write(term, in: window)
        key(.enter, in: window.firstResponder)
        await settle()
      }
      check(
        "Return adds a word and the field keeps the keyboard",
        page.store.words.map(\.term) == ["Figma", "Vercel"])
      for word in words {
        page.store.add(word.term)
        guard let id = page.store.words.first(where: { $0.term == word.term })?.id else { continue }
        for spelling in word.soundsLike { page.store.addSpelling(spelling, to: id) }
        page.store.setAlways(word.always, for: id)
      }
      await page.store.finish()
      await shot("added", window, folder)
    }

    /// Runs the text step, as a dictation does after its transcription.
    private static func dictate(_ text: String, _ model: AppModel) async -> String {
      guard let transcript = Transcript(text) else { return "" }
      return await model.vocabulary.store.processor.process(transcript).text
    }

    // MARK: Captures

    /// Names the state in `state.txt` and waits until the script has captured it in light and dark.
    private static func shot(_ name: String, _ window: NSWindow, _ folder: URL) async {
      for appearance in ["light", "dark"] {
        NSApplication.shared.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        await settle()
        let request = folder.appending(path: "state.txt")
        try? "\(name)-\(appearance) \(window.windowNumber)\n".write(
          to: request, atomically: true, encoding: .utf8)
        for _ in 0..<200 where FileManager.default.fileExists(atPath: request.path) {
          try? await Task.sleep(for: .milliseconds(50))
        }
      }
    }

    /// Draws the window as the active one, which it cannot be without taking the user's focus.
    private static func looksActive(_ window: NSWindow) {
      let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
      for name in [
        "isKeyWindow", "isMainWindow", "_hasActiveAppearance", "_hasActiveControls", "hasKeyAppearance",
        "hasMainAppearance",
      ] {
        class_replaceMethod(type(of: window), Selector((name)), imp_implementationWithBlock(yes), "B@:")
      }
      class_replaceMethod(
        type(of: NSApplication.shared), #selector(getter: NSApplication.isActive),
        imp_implementationWithBlock(yes), "B@:")
    }

    private static func settle() async { try? await Task.sleep(for: .milliseconds(500)) }

    private static func check(_ name: String, _ passed: Bool) {
      checks.append("\(passed ? "PASS" : "FAIL") \(name)")
    }

    // MARK: Events for this window

    private enum Key {
      case enter
      case escape
      case down
      case delete

      var code: UInt16 {
        switch self {
        case .enter: 36
        case .escape: 53
        case .down: 125
        case .delete: 51
        }
      }

      var characters: String {
        switch self {
        case .enter: "\r"
        case .escape: "\u{1B}"
        case .down: "\u{F701}"
        case .delete: "\u{7F}"
        }
      }
    }

    private static func key(_ key: Key, in responder: NSResponder?) {
      guard let responder, let event = keyDown(key.characters, code: key.code) else { return }
      responder.keyDown(with: event)
    }

    private static func write(_ text: String, in window: NSWindow) {
      for character in text {
        if let event = keyDown(String(character), code: 0) { window.firstResponder?.keyDown(with: event) }
      }
    }

    private static func keyDown(_ characters: String, code: UInt16) -> NSEvent? {
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
        characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
    }

    private static func click(_ view: NSView, at point: NSPoint) async {
      guard let window = view.window else { return }
      await mouse(in: window, at: view.convert(point, to: nil))
    }

    /// Goes through the app's event queue, where a real click comes from. The view under it must take
    /// the first click, which a window in the background keeps for itself.
    private static func mouse(in window: NSWindow, at place: NSPoint) async {
      guard let content = window.contentView else { return }
      let point = content.superview?.convert(place, from: nil) ?? place
      if let view = content.hitTest(point) {
        let yes: @convention(block) (AnyObject, AnyObject?) -> Bool = { _, _ in true }
        class_replaceMethod(
          type(of: view), #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(yes), "B@:@")
      }
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        guard
          let event = NSEvent.mouseEvent(
            with: type, location: place, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)
        else { continue }
        NSApplication.shared.postEvent(event, atStart: false)
        try? await Task.sleep(for: .milliseconds(50))
      }
      // A second click right away would count as a double click.
      try? await Task.sleep(for: .milliseconds(500))
    }

    private static func find<View: NSView>(
      _: View.Type, in window: NSWindow, where matches: (View) -> Bool
    ) -> View? {
      var views = window.contentView.map { [$0] } ?? []
      while let view = views.popLast() {
        if let view = view as? View, matches(view) { return view }
        views += view.subviews
      }
      return nil
    }
  }
#endif
