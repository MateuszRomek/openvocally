#if DEBUG
  import AppKit
  import ObjectiveC
  import Vocabulary
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary-harness")

  /// `scripts/vocabulary/page-shots.sh`. Launch with `-vocabularyHarness DIR -dataFolder DIR` to walk
  /// the Vocabulary page through its states, and with `-vocabularyFix YES` a fix in Transcripts. The window gets clicks and keys as events that this
  /// process makes for itself, so the user's mouse, keyboard and focus stay alone. Each state waits
  /// until the script has captured it, and `checks.txt` says what each action did.
  @MainActor enum VocabularyHarness {
    static var isRequested: Bool { UserDefaults.standard.string(forKey: "vocabularyHarness") != nil }

    private static let words: [(term: String, wrongSpellings: [String])] = [
      ("Claude", ["klod"]), ("Cursor", ["kursor", "cursor"]), ("Figma", []),
      ("GitHub", ["githab", "git hab"]),
      ("Kubernetes", []), ("Notion", []), ("PostgreSQL", ["post gres"]),
      ("Supabase", ["super base", "supa bejz", "superbase", "supabejs", "zupa base", "super bejs"]),
      ("Tailwind", []), ("TypeScript", []), ("useState", []), ("Vercel", ["wersel", "versel"]),
    ]

    static var checks: [String] = []
    /// Where the page drew its parts, from the top left of the window.
    static var frames: [VocabularyPart: CGRect] = [:]
    private static var keyWindow: NSWindow?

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
        if UserDefaults.standard.bool(forKey: "vocabularyFix") {
          await walkFix(model, window, folder)
        } else {
          await walk(model, page, window, folder)
        }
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
        let path = store.fileURL.path(percentEncoded: false)
        try? FileManager.default.setAttributes([.immutable: true], ofItemAtPath: path)
        await store.startOver()
        await shot("unreadable-locked", window, folder)
        try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path)
        let moved = "vocabulary-moved-\(UUID().uuidString.prefix(4)).json"
        try? FileManager.default.moveItem(
          at: store.fileURL, to: store.fileURL.deletingLastPathComponent().appending(path: moved))
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        await settle()
        check("moving the file away and coming back opens an empty list", store.state == .ready)
        await shot("started-over", window, folder)
        return
      }
      if store.words.count > 100 {
        await crowd(model, page, window, folder)
        return
      }
      if store.words.isEmpty {
        await shot("empty", window, folder)
        let empty = await columns(window)
        await addAsAPerson(page, window, folder)
        check(
          "the field stays where it was in the empty list",
          await columns(window) == empty && !empty.contains(nil))
      } else {
        await shot("relaunched", window, folder)
        return
      }

      await walkTheWords(page, window, folder)

      await search(page, window, folder)
    }

    private static func search(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      // The toolbar is beside the content, in the frame of the window.
      func field(below view: NSView?) -> NSSearchField? {
        view.flatMap { view in
          view as? NSSearchField ?? view.subviews.lazy.compactMap { field(below: $0) }.first
        }
      }
      _ = await wait(for: { field(below: window.contentView?.superview) != nil })
      guard let search = field(below: window.contentView?.superview) else {
        checks.append("FAIL no search field")
        return
      }
      let place = search.convert(search.bounds, to: nil)
      await mouse(in: window, at: NSPoint(x: place.midX, y: place.midY))
      write("ver", in: window)
      await settle()
      check("typing in the search finds a word", page.words.map(\.term) == ["Vercel"])
      check("the search is 180 to 200 points wide", (180...200).contains(place.width))
      check("and lower than the toolbar's own glass", place.height <= 30)
      check("and does not move with the keyboard in it", search.convert(search.bounds, to: nil) == place)
      await shot("search", window, folder)
      (window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
      await settle()
      check("Escape clears it", page.query.isEmpty && search.stringValue.isEmpty)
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
      if let field = newWordField(window),
        let list = find(
          NSScrollView.self, in: window, where: { $0.documentView.map { $0.bounds.height > 1000 } ?? false })
      {
        await click(field, at: NSPoint(x: 20, y: field.bounds.midY))
        let top = list.documentVisibleRect.minY
        write("Zed", in: window)
        key(.enter, in: window.firstResponder)
        await settle()
        check("a new word scrolls into view", abs(list.documentVisibleRect.minY - top) > 1000)
        check("and its field has the keyboard", newWordField(window)?.currentEditor() != nil)
        await shot("added", window, folder)
        let place = list.documentVisibleRect.minY
        page.query = "Term 495"
        await settle()
        page.query = ""
        await settle()
        check("a search takes the list away from it", abs(list.documentVisibleRect.minY - place) > 1000)
        write("zed", in: window)
        key(.enter, in: window.firstResponder)
        let isThere = { abs(list.documentVisibleRect.minY - place) < 100 }
        for _ in 0..<6 where !isThere() { await settle() }
        check("the same word again scrolls there again", isThere())
      } else {
        checks.append("FAIL no long list")
      }
      await tooltipRow(page, window, folder)
      await loseAndRetry(page, window, folder)
      window.setContentSize(narrow)
      await shot("crowd", window, folder)
      page.query = "wrong spelling 7"
      await settle()
      await shot("narrow-search", window, folder)
      await edit("Term 495", .wrongSpellings, page)
      await shot("narrow-editing", window, folder)
      write(", ej", in: window)
      key(.enter, in: window.firstResponder)
      await settle()
      await shot("narrow-too-short", window, folder)
      page.endEdit()
      await settle()
      check("the note stays when the field closes", page.refused != nil)
      try? await Task.sleep(for: .seconds(6))
      check("and goes away by itself", page.refused == nil)
      page.query = ""
    }

    private static func tooltipRow(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      await edit("Term 495", .term, page)
      check("the keyboard is in a row far down the list", typing(in: window)?.string == "Term 495")
      await shot("many-spellings", window, folder)
      page.cancelEdit()
    }

    /// A locked file stands in for a disk that refuses the write.
    private static func loseAndRetry(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      let path = page.store.fileURL.path(percentEncoded: false)
      try? FileManager.default.setAttributes([.immutable: true], ofItemAtPath: path)
      page.store.add("Linear")
      await page.store.finish()
      await shot("unsaved", window, folder)
      try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path)
      page.store.save()
      await page.store.finish()
    }

    private static func walkTheWords(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      func word(_ term: String) -> VocabularyStore.Word? { page.store.words.first { $0.term == term } }
      func press(_ key: Key) async { await Self.press(key, in: window) }
      func enter(_ text: String) async {
        (window.firstResponder as? NSTextView)?.selectAll(nil)
        write(text, in: window)
        await press(.enter)
      }

      await geometry(page, window, folder)

      guard await click("Claude", .wrongSpellings, page, window) else { return }
      check("a click on the left side edits it", typing(in: window)?.string == "klod")
      check(
        "with the insertion point at the end",
        typing(in: window)?.selectedRange() == NSRange(location: 4, length: 0))
      await shot("editing-spellings", window, folder)
      write(", cloud", in: window)
      await press(.enter)
      check("Return closes the field", page.edit == nil)
      await press(.enter)
      await enter("klod, ej")
      check("one that is too short keeps the field", page.edit != nil)
      await shot("too-short", window, folder)
      await enter("kursor, klod")
      await press(.enter)
      write("nonsense", in: window)
      await press(.escape)
      check("Escape closes it", page.edit == nil)
      await press(.enter)
      (window.firstResponder as? NSTextView)?.selectAll(nil)
      key(.delete, in: window.firstResponder)
      await press(.enter)
      await shot("focused-add", window, folder)

      guard await click("Claude", .term, page, window) else { return }
      check("a click on the right side edits the word", typing(in: window)?.string == "Claude")
      await shot("editing-word", window, folder)
      await enter("Claude Code")
      await press(.enter)
      (window.firstResponder as? NSTextView)?.selectAll(nil)
      write("Claude", in: window)
      guard await click("Figma", .wrongSpellings, page, window, keepsEdit: true) else { return }
      check("a click on another side keeps what was typed", word("Claude") != nil)
      check("and edits that one", typing(in: window)?.string == "")
      write("figmar", in: window)
      if let content = window.contentView {
        let header = NSPoint(x: content.bounds.maxX - 60, y: 70)
        await mouse(in: window, at: content.convert(header, to: nil))
      }
      check("a click elsewhere keeps it too", word("Figma")?.wrongSpellings == ["figmar"] && page.edit == nil)

      guard await click("Figma", .term, page, window) else { return }
      await enter("claude")
      await press(.down)
      await press(.delete)
      check("Down and Delete delete the next word", word("Cursor") == nil)
      window.undoManager?.undo()
      await settle()
      check("Undo brings it back", word("Cursor") != nil)

      if let field = newWordField(window) {
        await click(field, at: NSPoint(x: 20, y: field.bounds.midY))
      }
      await press(.down)
      await press(.enter)
      check("Down from the new word goes to the first word", typing(in: window)?.string == "Claude")
      await press(.escape)
      await hover("Kubernetes", page, window)
      await shot("hover", window, folder)

      guard await click("Kubernetes", .term, page, window), let content = window.contentView,
        let editor = typing(in: window), let id = word("Kubernetes")?.id, let field = frames[.side(.term, id)]
      else { return }
      editor.selectAll(nil)
      write("K8s", in: window)
      await mouse(in: window, at: NSPoint(x: field.maxX - 20, y: content.bounds.height - field.midY))
      check(
        "a click on Delete during an edit deletes the word",
        word("K8s") == nil && word("Kubernetes") == nil)
    }

    // MARK: Geometry

    private static let wide = NSSize(width: 1400, height: 670)
    private static let narrow = NSSize(width: 768, height: 550)

    /// The field above the list, in the widest and the narrowest window.
    private static func columns(_ window: NSWindow) async -> [CGRect?] {
      var found: [CGRect?] = []
      await resized(window, to: [wide, narrow]) { _ in found.append(frames[.newWord]) }
      return found
    }

    private static func resized(
      _ window: NSWindow, to sizes: [NSSize], _ action: (NSSize) async -> Void
    ) async {
      let size = window.contentView?.frame.size ?? window.frame.size
      for size in sizes {
        window.setContentSize(size)
        await settle()
        await action(size)
      }
      window.setContentSize(size)
      await settle()
    }

    /// The form draws its card itself, as a layer in the list with a card's corners.
    private static func card(_ window: NSWindow) -> CGRect? {
      guard let root = window.contentView?.layer else { return nil }
      var found: CGRect?
      _ = find(NSScrollView.self, in: window) { scroll in
        var layers = [scroll.documentView?.layer].compactMap(\.self)
        while let layer = layers.popLast() {
          if layer.cornerRadius == 12 {
            let frame = layer.convert(layer.bounds, to: root)
            found =
              root.contentsAreFlipped()
              ? frame
              : frame.offsetBy(
                dx: 0, dy: root.bounds.height - frame.maxY - frame.minY)
          }
          layers += layer.sublayers ?? []
        }
        return found != nil
      }
      return found
    }

    private static func geometry(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      func isNear(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 0.5 }
      func describe(_ frame: CGRect?) -> String {
        frame.map { "x \($0.minX) to \($0.maxX), y \($0.minY) to \($0.maxY)" } ?? "nothing"
      }
      guard let id = page.store.words.first(where: { $0.term == "Kubernetes" })?.id,
        let next = page.word(after: id), let calm = page.words.dropFirst().first?.id
      else { return }
      await resized(window, to: [wide, narrow]) { size in
        let name = "at \(Int(size.width)) pt"
        guard let field = frames[.newWord], let card = card(window), let row = frames[.row(id)] else {
          checks.append(
            "FAIL no frames \(name): field \(describe(frames[.newWord])), card \(describe(card(window))), "
              + "row \(describe(frames[.row(id)]))")
          return
        }
        check(
          "\(name) the field and the card have the same edges (\(describe(field)); \(describe(card)))",
          isNear(field.minX, card.minX) && isNear(field.maxX, card.maxX))
        check("\(name) the field and a row are 44 high", isNear(field.height, 44) && isNear(row.height, 44))
        if let line = frames[.divider(calm)] {
          check(
            "\(name) a divider ends 14 from the card (\(describe(line)))",
            isNear(line.minX - card.minX, 14) && isNear(card.maxX - line.maxX, 14))
        } else {
          checks.append("FAIL no divider \(name)")
        }
        if size == wide { await shot("wide", window, folder) }

        await hover("Kubernetes", page, window)
        let wash = frames[.wash(id)]
        check(
          "\(name) the wash is 4 inside the card and the row (\(describe(wash)))",
          wash.map {
            isNear($0.minX - card.minX, 4) && isNear(card.maxX - $0.maxX, 4)
              && isNear($0.minY - row.minY, 4) && isNear(row.maxY - $0.maxY, 4) && card.contains($0)
          } ?? false)
        check(
          "\(name) no divider touches the wash",
          wash != nil && frames[.divider(id)] == nil && frames[.divider(next)] == nil)
        if size == wide { await shot("wide-hover", window, folder) }
        await stopHover(window)
        check("\(name) the wash goes with the pointer", frames[.wash(id)] == nil)

        for side in [VocabularyPage.Side.wrongSpellings, .term] {
          await edit("Kubernetes", side, page)
          let name = "\(name), with the \(side == .term ? "word" : "wrong spellings") in a field,"
          let left = frames[.side(.wrongSpellings, id)]
          let right = frames[.side(.term, id)]
          check(
            "\(name) both fields are 36 high and 4 inside the card (\(describe(left)); \(describe(right)))",
            [left, right].allSatisfy { $0.map { isNear($0.height, 36) } ?? false }
              && left.map { isNear($0.minX - card.minX, 4) } ?? false
              && right.map { isNear(card.maxX - $0.maxX, 4) } ?? false)
          check(
            "\(name) the row is as high as before",
            frames[.row(id)] == row)
          check("\(name) there is no wash", frames[.wash(id)] == nil)
          if side == .wrongSpellings, let editor = typing(in: window) {
            let text =
              editor.convert(editor.bounds, to: nil).minX + (editor.textContainer?.lineFragmentPadding ?? 0)
            check("\(name) the text starts 14 from the card (\(text))", isNear(text - card.minX, 14))
          }
          page.cancelEdit()
          await settle()
        }
      }
    }

    // MARK: Rows

    /// Where a side of a row is, which its field shows. SwiftUI draws the row without views of its own.
    private static func place(
      of term: String, _ side: VocabularyPage.Side, _ page: VocabularyPage, _ window: NSWindow
    ) async -> NSPoint? {
      await edit(term, side, page)
      defer { page.cancelEdit() }
      guard let editor = typing(in: window) else {
        checks.append("FAIL no field for \(term)")
        return nil
      }
      return editor.convert(NSPoint(x: 12, y: editor.bounds.midY), to: nil)
    }

    private static func edit(_ term: String, _ side: VocabularyPage.Side, _ page: VocabularyPage) async {
      guard let id = page.store.words.first(where: { $0.term == term })?.id else { return }
      page.begin(.init(word: id, side: side))
      await settle()
    }

    /// With `keepsEdit`, `term` is found from the side that is being edited, in the same column width.
    private static func click(
      _ term: String, _ side: VocabularyPage.Side, _ page: VocabularyPage, _ window: NSWindow,
      keepsEdit: Bool = false
    ) async -> Bool {
      var target: NSPoint?
      if keepsEdit, let open = page.edit, let typed = typing(in: window)?.string {
        target = await place(of: term, side, page, window)
        page.begin(open)
        page.typed = typed
        await settle()
      } else {
        target = await place(of: term, side, page, window)
        await settle()
      }
      guard let target else { return false }
      await mouse(in: window, at: target)
      await settle()
      return true
    }

    /// Moves the pointer over a row, for the app only: the user's stays where it is.
    private static func hover(
      _ term: String, _ page: VocabularyPage, _ window: NSWindow
    ) async {
      guard let place = await place(of: term, .term, page, window) else { return }
      looksActive(window)
      await pointer(.mouseEntered, at: place, window)
    }

    private static func stopHover(_ window: NSWindow) async { await pointer(.mouseExited, at: .zero, window) }

    /// SwiftUI looks up the row under the pointer when the pointer enters or leaves one of its views.
    private static func pointer(_ type: NSEvent.EventType, at place: NSPoint, _ window: NSWindow) async {
      _ = find(NSView.self, in: window) { view in
        for area in view.trackingAreas where area.owner === view && area.options.contains(.mouseMoved) {
          let event = NSEvent.enterExitEvent(
            with: type, location: place, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()),
            userData: nil)
          guard let event else { continue }
          if type == .mouseEntered { view.mouseEntered(with: event) } else { view.mouseExited(with: event) }
        }
        return false
      }
      await settle()
    }

    private static func typing(in window: NSWindow) -> NSTextView? { window.firstResponder as? NSTextView }

    private static func newWordField(_ window: NSWindow) -> NSTextField? {
      find(NSTextField.self, in: window) { $0.placeholderString == "Add a word, such as Supabase" }
    }

    private static func addAsAPerson(_ page: VocabularyPage, _ window: NSWindow, _ folder: URL) async {
      guard let field = newWordField(window) else {
        checks.append("FAIL no field for a new word")
        return
      }
      await click(field, at: NSPoint(x: 20, y: field.bounds.midY))
      await settle()
      write("Vercel", in: window)
      await shot("adding", window, folder)
      await press(.enter, in: window)
      check("Return adds the word", page.store.words.map(\.term) == ["Vercel"])
      check(
        "and the field is empty and has the keyboard", await wait(for: { typing(in: window)?.string == "" }))
      await shot("added-first", window, folder)
      write("vercel", in: window)
      await press(.enter, in: window)
      await shot("adding-exists", window, folder)
      for word in words { page.store.add(word.term, wrongSpellings: word.wrongSpellings) }
      await page.store.finish()
      page.clearNotes()
      await shot("words", window, folder)
    }

    // MARK: Captures

    /// Names the state in `state.txt` and waits until the script has captured it in light and dark, or in
    /// the one appearance of `-vocabularyAppearance`.
    static func shot(_ name: String, _ window: NSWindow, _ folder: URL) async {
      let only = UserDefaults.standard.string(forKey: "vocabularyAppearance")
      for appearance in only.map({ [$0] }) ?? ["light", "dark"] {
        NSApplication.shared.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        await settle()
        let request = folder.appending(path: "state.txt")
        let windows = [window] + (window.childWindows ?? [])
        let numbers = windows.map { String($0.windowNumber) }.joined(separator: " ")
        try? "\(name)-\(appearance) \(numbers)\n".write(
          to: request, atomically: true, encoding: .utf8)
        for _ in 0..<200 where FileManager.default.fileExists(atPath: request.path) {
          try? await Task.sleep(for: .milliseconds(50))
        }
      }
    }

    /// Draws the window as the active one, which it cannot be without taking the user's focus.
    static func looksActive(_ window: NSWindow) {
      let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
      let isKey: @convention(block) (NSWindow) -> Bool = { window in
        MainActor.assumeIsolated { window === keyWindow }
      }
      // A closed popover's window goes away with this, and asks `isKeyWindow` while it does.
      let last = keyWindow
      keyWindow = window
      withExtendedLifetime(last) {}
      class_replaceMethod(
        type(of: window), #selector(getter: NSWindow.isKeyWindow), imp_implementationWithBlock(isKey), "B@:")
      for name in [
        "isMainWindow", "_hasActiveAppearance", "_hasActiveControls", "hasKeyAppearance", "hasMainAppearance",
      ] {
        class_replaceMethod(type(of: window), Selector((name)), imp_implementationWithBlock(yes), "B@:")
      }
      class_replaceMethod(
        type(of: NSApplication.shared), #selector(getter: NSApplication.isActive),
        imp_implementationWithBlock(yes), "B@:")
      if window.canBecomeMain { window.becomeKey() }
    }

    /// A busy Mac can need longer than `settle()`.
    static func wait(for condition: () -> Bool) async -> Bool {
      for _ in 0..<10 where !condition() { await settle() }
      return condition()
    }

    static func settle() async { try? await Task.sleep(for: .milliseconds(500)) }

    static func check(_ name: String, _ passed: Bool) {
      checks.append("\(passed ? "PASS" : "FAIL") \(name)")
    }

    // MARK: Events for this window

    enum Key {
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

    static func press(_ key: Key, in window: NSWindow) async {
      if let event = keyDown(key.characters, code: key.code) { window.sendEvent(event) }
      await settle()
    }

    static func key(_ key: Key, in responder: NSResponder?) {
      guard let responder, let event = keyDown(key.characters, code: key.code) else { return }
      responder.keyDown(with: event)
    }

    static func write(_ text: String, in window: NSWindow) {
      for character in text {
        if let event = keyDown(String(character), code: 0) { window.firstResponder?.keyDown(with: event) }
      }
    }

    static func keyDown(_ characters: String, code: UInt16) -> NSEvent? {
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
        characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
    }

    static func click(_ view: NSView, at point: NSPoint) async {
      guard let window = view.window else { return }
      await mouse(in: window, at: view.convert(point, to: nil))
    }

    /// Goes through the app's event queue, where a real click comes from. The view under it must take
    /// the first click, which a window in the background keeps for itself. With `end`, a drag.
    static func mouse(
      in window: NSWindow, at place: NSPoint, clicks: Int = 1, to end: NSPoint? = nil,
      beforeRelease: () -> Void = {}
    ) async {
      guard let content = window.contentView else { return }
      let point = content.superview?.convert(place, from: nil) ?? place
      if let view = content.hitTest(point) {
        let yes: @convention(block) (AnyObject, AnyObject?) -> Bool = { _, _ in true }
        class_replaceMethod(
          type(of: view), #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(yes), "B@:@")
      }
      func post(_ type: NSEvent.EventType, at place: NSPoint, clicks: Int) async {
        guard
          let event = NSEvent.mouseEvent(
            with: type, location: place, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: clicks, pressure: 1)
        else { return }
        NSApplication.shared.postEvent(event, atStart: false)
        try? await Task.sleep(for: .milliseconds(50))
      }
      for click in 1...clicks {
        await post(.leftMouseDown, at: place, clicks: click)
        if let end, click == clicks {
          for step in 1...5 {
            let part = CGFloat(step) / 5
            let point = NSPoint(
              x: place.x + (end.x - place.x) * part, y: place.y + (end.y - place.y) * part)
            await post(.leftMouseDragged, at: point, clicks: click)
          }
        }
        if click == clicks { beforeRelease() }
        await post(.leftMouseUp, at: end ?? place, clicks: click)
      }
      // A second click right away would count as a double click.
      try? await Task.sleep(for: .milliseconds(500))
    }

    static func find<View: NSView>(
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
