#if FEATURE_VOCABULARY
  import AppKit
  import DictationCore
  import Vocabulary

  extension VocabularyHarness {
    private static let transcripts = [
      "Przenieś ten filtr do use state i sprawdź.",
      "To nie jest dobry pomysł. Zostaw to na Vercel jeszcze dzisiaj.",
      plain(8) + " Nobody asked for the figment then. " + plain(52),
      "Open the project in kursor and look at the second tab.",
      "Deploy the new page to wersel and ask the team for a review. If the build is slow, open a pull "
        + "request with the smaller images first, and tell me when it is live.",
    ]

    private static func plain(_ count: Int) -> String {
      Array(repeating: "The list was longer than anyone had planned for this week.", count: count)
        .joined(separator: " ")
    }

    /// Fixes misheard words in the detail of a transcript, with the clicks and keys of a person.
    static func walkFix(_ model: AppModel, _ window: NSWindow, _ folder: URL) async {
      let store = model.vocabulary.store
      guard let database = await model.history.open() else {
        checks.append("FAIL no database")
        return
      }
      for (number, text) in transcripts.enumerated() {
        guard let transcript = Transcript(text) else { continue }
        try? await database.save(
          DictationEntry(
            session: .synthetic(UInt64(number + 1)), mode: .pushToTalk, pressedAt: .now(),
            recordingDuration: .seconds(9), transcript: transcript,
            target: TargetApp(name: "Notes", bundleIdentifier: "com.apple.Notes")))
      }
      model.screen = .transcripts
      await settle()

      guard let view = await open(0, window) else { return }
      await shot("pane", window, folder)
      await select("wersel", in: view)
      check("a double click offers Fix", popover(of: window) != nil && field(in: window) == nil)
      check("and leaves the keyboard with the text", window.firstResponder === view)
      check("and copies the word", copied(from: view) == "wersel")
      await shot("offer", window, folder)
      await press(.escape, in: window)
      check("Escape closes it", popover(of: window) == nil)
      check("and keeps the transcript open", view.window != nil)
      await press(.escape, in: window)
      check("a second Escape closes the transcript", view.window == nil)

      guard let view = await open(0, window) else { return }
      await select("wersel", in: view)
      await clickFix(window)
      check("a click on Fix opens a field with the keyboard", field(in: window)?.currentEditor() != nil)
      let typing = field(in: window)?.currentEditor()
      check(
        "the field starts with the word, selected",
        typing?.string == "wersel" && typing?.selectedRange == NSRange(location: 0, length: 6))
      await shot("field", window, folder)
      await pressReturn(window)
      check("Return without a change closes it", popover(of: window) == nil && store.words.isEmpty)
      await select("wersel", in: view)
      await clickFix(window)
      await type("Vercel", window)
      check("a word that is not ordinary shows no checkbox", checkbox(in: window) == nil)
      check("the vocabulary is the same until Return", store.words.isEmpty)
      await pressReturn(window)
      check("Return closes it", popover(of: window) == nil)
      check("the vocabulary has the word", store.words.map(\.term) == ["Vercel"])
      check("with the wrong spelling", store.words.first?.soundsLike == ["wersel"])
      check("the transcript stays as it was", view.string == transcripts.last)
      let next = await dictate("Move it to wersel today.", model)
      check("the next dictation has the word", next == "Move it to Vercel today.")

      var shownInDrag = true
      await select("pull request", in: view, drag: true) { shownInDrag = popover(of: window) != nil }
      check("nothing shows while the mouse is down", !shownInDrag)
      check("a drag over two words offers Fix", popover(of: window) != nil)
      await select("team", in: view)
      check("another word takes the popover over", popover(of: window) != nil)
      await select("build is slow, open", in: view, drag: true)
      check("words with a comma between them offer nothing", popover(of: window) == nil)
      await select("Deploy the new page to wersel and ask", in: view, drag: true)
      check("a long selection is selected", view.selectedRange().length > 30)
      check("and offers nothing", popover(of: window) == nil)
      await shot("long", window, folder)
      await fixFromTheMenu(view, window, store)

      await select("review", in: view)
      check("a word offers Fix before another transcript opens", popover(of: window) != nil)
      guard let view = await open(1, window) else { return }
      check("another transcript closes it", popover(of: window) == nil)
      await fixAnOrdinaryWord(view, window, folder, model)

      guard let view = await open(3, window) else { return }
      await fixSeveralOrdinaryWords(view, window, folder, model)

      guard let view = await open(4, window) else { return }
      await fixEnglishWordsInPolish(view, window, folder, model)

      guard let view = await open(2, window) else { return }
      await select("list", in: view)
      check("a word in a long transcript offers Fix", popover(of: window) != nil)
      await scroll(view)
      check("scrolling closes it", popover(of: window) == nil)
      await moveTheText(view, window, folder)
    }

    /// The text moves under the open field, and the pane gets another width.
    private static func moveTheText(_ view: NSTextView, _ window: NSWindow, _ folder: URL) async {
      let word = "figment"
      await scroll(view, by: -1000)
      await select(word, in: view)
      await clickFix(window)
      check("the field opens", field(in: window) != nil)
      await scroll(view)
      check("scrolling closes an empty field", popover(of: window) == nil)
      looksActive(window)

      await scroll(view, by: -1000)
      await select(word, in: view)
      await clickFix(window)
      await type("Figma", window)
      func distance() -> CGFloat? {
        guard let popover = popover(of: window) else { return nil }
        let range = (view.string as NSString).range(of: word)
        return popover.frame.maxY - view.firstRect(forCharacterRange: range, actualRange: nil).minY
      }
      let before = distance()
      await scroll(view, by: 20)
      let after = distance()
      check("a field with text stays", field(in: window)?.stringValue == "Figma")
      check("and at its word", before.flatMap { before in after.map { abs(before - $0) < 2 } } == true)
      await shot("moved", window, folder)
      await scroll(view, by: 400)
      check("until the word is out of sight", popover(of: window) == nil)
      looksActive(window)

      await scroll(view, by: -1000)
      await select(word, in: view)
      check("Fix shows before the pane changes its width", popover(of: window) != nil)
      let width = view.frame.width
      await widenPane(of: view, by: 40)
      check("a drag of the divider widens the pane", view.frame.width > width)
      check("which closes Fix", popover(of: window) == nil)
      check(
        "and the lines fit it", view.textContainer.map { abs($0.size.width - view.bounds.width) < 1 } == true)
    }

    /// Drags the divider before the pane to the left.
    private static func widenPane(of view: NSView, by points: CGFloat) async {
      guard let window = view.window, let scroll = view.enclosingScrollView else { return }
      let edge = scroll.convert(NSPoint(x: scroll.bounds.minX, y: scroll.bounds.midY), to: nil)
      await mouse(in: window, at: edge, to: NSPoint(x: edge.x - points, y: edge.y))
    }

    private static func fixSeveralOrdinaryWords(
      _ view: NSTextView, _ window: NSWindow, _ folder: URL, _ model: AppModel
    ) async {
      let store = model.vocabulary.store
      await select("To nie", in: view, drag: true)
      await clickFix(window)
      await type("Tony", window)
      check("several ordinary words show the checkbox", checkbox(in: window) != nil)
      await shot("ordinary-words", window, folder)
      if let popover = popover(of: window), let checkbox = checkbox(in: window) {
        await mouse(in: popover, at: checkbox)
      }
      await shot("ordinary-words-off", window, folder)
      await pressReturn(window)
      let tony = store.words.first { $0.term == "Tony" }
      check(
        "Return with it off adds the word alone", tony?.soundsLike == [] && tony?.isAlways("to nie") == false)
      let sentence = "To nie jest dobry pomysł."
      check("the next dictation keeps the ordinary words", await dictate(sentence, model) == sentence)

      await select("Vercel", in: view)
      await clickFix(window)
      await type("Versel", window)
      await shot("in-vocabulary", window, folder)
      await pressReturn(window)
      check("a word of the vocabulary can't be a wrong spelling", popover(of: window) != nil)
      check("and nothing is added", !store.words.contains { $0.term == "Versel" })
      if let popover = popover(of: window) { await press(.escape, in: popover) }
      looksActive(window)
    }

    private static func fixAnOrdinaryWord(
      _ view: NSTextView, _ window: NSWindow, _ folder: URL, _ model: AppModel
    ) async {
      let store = model.vocabulary.store
      await select("kursor", in: view)
      await clickFix(window)
      await type("Cursor", window)
      await shot("ordinary", window, folder)
      check("an ordinary word shows the checkbox", checkbox(in: window) != nil)
      check("and the vocabulary has not changed", !store.words.contains { $0.term == "Cursor" })
      await pressReturn(window)
      let word = store.words.first { $0.term == "Cursor" }
      check(
        "Return saves it, on",
        word?.isAlways("kursor") == true && word?.isAlways("cursor") == false
          && word?.soundsLike == ["kursor"])
      check("the next dictation has it", await dictate("Open kursor.", model) == "Open Cursor.")
    }

    private static func fixEnglishWordsInPolish(
      _ view: NSTextView, _ window: NSWindow, _ folder: URL, _ model: AppModel
    ) async {
      await select("use state", in: view, drag: true)
      await clickFix(window)
      await type("useState", window)
      check("English words in a Polish sentence show no checkbox", checkbox(in: window) == nil)
      await shot("english-in-polish", window, folder)
      await pressReturn(window)
      let word = model.vocabulary.store.words.first { $0.term == "useState" }
      check(
        "Return saves them, not always",
        word?.isAlways("use state") == false && word?.soundsLike == ["use state"])
      check(
        "the next dictation has the term",
        await dictate("Przenieś to do use state.", model) == "Przenieś to do useState.")
      let english = "We use state funds."
      check("and English keeps the words", await dictate(english, model) == english)
    }

    private static func fixFromTheMenu(_ view: NSTextView, _ window: NSWindow, _ store: VocabularyStore) async
    {
      await select("smaller images", in: view, drag: true)
      let place = view.convert(rect(of: "images", in: view).center, to: nil)
      guard
        let event = NSEvent.mouseEvent(
          with: .rightMouseDown, location: place, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
          eventNumber: 0, clickCount: 1, pressure: 1), let menu = view.menu(for: event)
      else {
        checks.append("FAIL no menu")
        return
      }
      menu.update()
      check("the menu has Fix…", menu.item(at: 0)?.title == "Fix…" && menu.item(at: 0)?.isEnabled == true)
      menu.performActionForItem(at: 0)
      await settle()
      check("and it opens the field", field(in: window) != nil)
      await type("Something", window)
      if let popover = popover(of: window) { await press(.escape, in: popover) }
      check("Escape closes the field", popover(of: window) == nil)
      check("and adds nothing", store.words.count == 1)
      view.setSelectedRange(NSRange(location: 0, length: view.string.utf16.count))
      check("a long selection has no Fix… in the menu", view.menu(for: event)?.item(withTitle: "Fix…") == nil)
    }

    // MARK: The transcript

    private static func open(_ row: Int, _ window: NSWindow) async -> NSTextView? {
      // The same row again after the detail closed would be no change.
      TranscriptsHarness.driver.selectRow = nil
      await settle()
      TranscriptsHarness.driver.selectRow = row
      try? await Task.sleep(for: .seconds(1))
      let view = find(FixableTextView.self, in: window) { _ in true }
      if view == nil { checks.append("FAIL no text for row \(row)") }
      return view
    }

    private static func rect(of text: String, in view: NSTextView) -> NSRect {
      let range = (view.string as NSString).range(of: text)
      let onScreen = view.firstRect(forCharacterRange: range, actualRange: nil)
      return view.convert(view.window?.convertFromScreen(onScreen) ?? .zero, from: nil)
    }

    /// A double click on a word, or a drag from the first word to the last.
    private static func select(
      _ text: String, in view: NSTextView, drag: Bool = false, beforeRelease: () -> Void = {}
    ) async {
      guard let window = view.window else { return }
      let words = text.split(separator: " ")
      let first = rect(of: text, in: view)
      let place = { (x: CGFloat, y: CGFloat) in view.convert(NSPoint(x: x, y: y), to: nil) }
      if drag {
        let end = view.firstRect(
          forCharacterRange: NSRange(
            location: (view.string as NSString).range(of: text).upperBound - 1, length: 1), actualRange: nil)
        let last = view.convert(window.convertFromScreen(end), from: nil)
        await mouse(
          in: window, at: place(first.minX + 1, first.midY), to: place(last.maxX - 1, last.midY),
          beforeRelease: beforeRelease)
      } else if words.count == 1 {
        await mouse(in: window, at: place(first.midX, first.midY), clicks: 2, beforeRelease: beforeRelease)
      }
    }

    /// What Command-C puts on the clipboard, on another one: the user's stays as it is.
    private static func copied(from view: NSTextView) -> String? {
      let pasteboard = NSPasteboard.withUniqueName()
      defer { pasteboard.releaseGlobally() }
      view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes)
      return pasteboard.string(forType: .string)
    }

    private static func scroll(_ view: NSTextView, by points: Int32 = 60) async {
      guard
        let wheel = CGEvent(
          scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -points, wheel2: 0, wheel3: 0),
        let event = NSEvent(cgEvent: wheel)
      else { return }
      view.enclosingScrollView?.scrollWheel(with: event)
      await settle()
    }

    // MARK: The popover

    private static func popover(of window: NSWindow) -> NSWindow? {
      window.childWindows?.first { $0.isVisible }
    }

    private static func field(in window: NSWindow) -> NSTextField? {
      popover(of: window).flatMap { find(NSTextField.self, in: $0) { $0.isEditable } }
    }

    /// SwiftUI draws the checkbox without a view of its own, so this is the place below the field.
    private static func checkbox(in window: NSWindow) -> NSPoint? {
      guard let field = field(in: window), let popover = popover(of: window) else { return nil }
      let place = field.convert(field.bounds, to: nil)
      let hasRoom = place.minY > popover.frame.height - place.maxY + 10
      return hasRoom ? NSPoint(x: place.minX + 8, y: place.minY - 16) : nil
    }

    private static func clickFix(_ window: NSWindow) async {
      guard let popover = popover(of: window), let content = popover.contentView else {
        checks.append("FAIL no Fix")
        return
      }
      await mouse(in: popover, at: content.convert(content.bounds.center, to: nil))
      if let popover = self.popover(of: window) { looksActive(popover) }
      await settle()
    }

    private static func type(_ text: String, _ window: NSWindow) async {
      guard let popover = popover(of: window) else { return }
      write(text, in: popover)
      await settle()
    }

    private static func pressReturn(_ window: NSWindow) async {
      guard let popover = popover(of: window) else { return }
      key(.enter, in: popover.firstResponder)
      await settle()
      looksActive(window)
    }
  }

  extension NSRect {
    var center: NSPoint { NSPoint(x: midX, y: midY) }
  }
#endif
