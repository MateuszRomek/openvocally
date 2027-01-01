#if FEATURE_LEARN_FROM_EDITS
  import AppKit
  import DictationCore
  import SwiftUI
  import Testing

  @testable import Overlay
  @testable import OverlayCore

  extension PillWindowTests {
    /// The real host and its panels on displays far outside the desktop. Clicks go straight to the
    /// panels, and the text field never asks for the keyboard. `OfferDemo` checks the focus itself.
    @MainActor @Suite(.serialized) struct WordOfferHostTests {
      enum Place: CaseIterable { case word, pill }

      @MainActor final class Rig {
        let desk: PillHostTests.Desk
        let host: WordOfferHost
        private(set) var answers: [WordOfferAnswer] = []
        private(set) var announcements: [String] = []
        static let spot = WordSpot(
          word: CGRect(x: -39_500, y: -39_500, width: 50, height: 18), caret: nil)

        init(reduceMotion: Bool = true) {
          let desk = PillHostTests.Desk(reduceMotion: reduceMotion)
          self.desk = desk
          host = WordOfferHost(
            pill: desk.host, displays: { desk.displays }, pointer: { desk.pointer }, takesKeys: false,
            reduceMotion: reduceMotion)
          host.onAnswer = { [weak self] in self?.answers.append($0) }
          desk.host.announce = { [weak self] label, _ in self?.announcements.append(label) }
        }

        deinit {
          MainActor.assumeIsolated {
            host.hide(atOnce: true)
            host.capsule.panel.close()
          }
        }

        func show(_ word: String = "Ikei", at place: Place) {
          PillStageRig.atRest {
            host.show(word, heardAs: "ikeji", at: place == .word ? Self.spot : nil)
          }
        }

        /// The display the word is on, with room kept for a Dock.
        func addDock() {
          desk.displays[0] = OverlayDisplay(
            id: 1, screen: ScreenGeometry(frame: Self.frame, visibleFrame: Self.frame.insetBy(dx: 0, dy: 80)))
        }

        static let frame = PillHostTests.Desk.notch.screen.frame

        /// A word or a caret on `frame`.
        static func line(x: CGFloat = 400, y: CGFloat, height: CGFloat = 18) -> CGRect {
          CGRect(x: frame.minX + x, y: frame.minY + y, width: 50, height: height)
        }

        /// The capsule as drawn, in global screen points.
        var capsule: CGRect? { host.capsule.model.shape.map(host.capsule.panel.onScreen) }

        func click(_ part: WordOfferHost.Part) { PillStageRig.atRest { host.click(part) } }

        func edit() async throws {
          click(.word)
          try await PillStageRig.until("the field opens") { self.host.field.isOpen }
        }

        func type(_ text: String) throws {
          try #require(host.field.firstResponder as? NSTextView).insertText(
            text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }

        func press(_ key: Selector) throws {
          try #require(host.field.firstResponder as? NSTextView).doCommand(by: key)
        }

        func answered(_ expected: [WordOfferAnswer]) async throws {
          try await PillStageRig.until("\(expected.count) answers") { self.answers.count >= expected.count }
          #expect(answers == expected)
        }

        func panel(_ place: Place) throws -> NSPanel {
          try #require(place == .word ? host.capsule.panel : desk.host.windows[1])
        }
      }

      static let enter = #selector(NSResponder.insertNewline(_:))
      static let escape = #selector(NSResponder.cancelOperation(_:))

      @Test(arguments: Place.allCases, [false, true])
      func `a click on Add reports the word once, however often it is pressed`(
        place: Place, reduceMotion: Bool
      ) async throws {
        let rig = Rig(reduceMotion: reduceMotion)
        rig.show(at: place)
        rig.click(.add)
        rig.click(.add)
        try await rig.answered([.add("Ikei")])
        rig.host.check()
        rig.click(.add)
        try await Task.sleep(for: .milliseconds(50))
        #expect(rig.answers == [.add("Ikei")])
        #expect(try !rig.panel(place).canBecomeKey)
      }

      @Test(arguments: Place.allCases)
      func `Return and Add report the typed word, Escape brings the offered one back`(place: Place)
        async throws
      {
        for way in ["Return", "Add", "Escape"] {
          let rig = Rig()
          rig.show(at: place)
          try await rig.edit()
          #expect(rig.host.field.canBecomeKey)
          try rig.type(" IKEA ")
          switch way {
          case "Return": try rig.press(Self.enter)
          case "Add": rig.click(.add)
          default: try rig.press(Self.escape)
          }
          try await rig.answered([.edit, way == "Escape" ? .cancelEdit : .add("IKEA")])
          #expect(!rig.host.field.canBecomeKey)
          #expect(!rig.host.field.isVisible)
          if way == "Escape" {
            let word = OfferLine(WordOffer(heard: "", word: "Ikei"), in: .capsule).wordWidth
            try await PillStageRig.until("the line is short again") {
              rig.host.highlight?.width == word + 2 * OfferForm.wordInset
            }
            let used = rig.host.field
            try await rig.edit()
            // macOS can lose a panel that waited ordered out for the next word.
            #expect(rig.host.field !== used)
            rig.click(.add)
            try await rig.answered([.edit, .cancelEdit, .edit, .add("Ikei")])
          }
        }
      }

      @Test func `an emptied word is not added`() async throws {
        let rig = Rig()
        rig.show(at: .word)
        try await rig.edit()
        try rig.type("  ")
        try rig.press(Self.enter)
        try await rig.answered([.edit, .cancelEdit])
      }

      @Test func `a dictation closes the field in the pill, and the offer comes back after it`() async throws
      {
        let rig = Rig()
        rig.show(at: .pill)
        try await rig.edit()
        rig.desk.host.show(.starting(.pushToTalk))
        #expect(!rig.host.field.canBecomeKey)
        #expect(rig.answers == [.edit, .cancelEdit])
        PillStageRig.atRest { rig.desk.host.show(.idle) }
        rig.click(.add)
        try await rig.answered([.edit, .cancelEdit, .add("Ikei")])
      }

      @Test(arguments: [false, true])
      func `the pill stays where the word is being typed when the pointer goes to another display`(
        reduceMotion: Bool
      ) async throws {
        let rig = Rig(reduceMotion: reduceMotion)
        rig.show(at: .pill)
        try await rig.edit()
        try rig.type("IKEA")
        rig.desk.pointer = PillHostTests.Desk.centre(of: rig.desk.displays[1])
        rig.desk.host.send(.pointer(movedOnto: 2))
        #expect(rig.desk.host.drawnDisplays == [1])
        #expect(rig.host.field.canBecomeKey)
        try #require(rig.host.field.word == "IKEA")
        try rig.press(Self.enter)
        try await rig.answered([.edit, .add("IKEA")])
        #expect(rig.desk.host.drawnDisplays == [2])
      }

      @Test func `a dictation leaves the display where the word was being typed`() async throws {
        let rig = Rig()
        rig.show(at: .pill)
        try await rig.edit()
        rig.desk.pointer = PillHostTests.Desk.centre(of: rig.desk.displays[1])
        rig.desk.host.send(.pointer(movedOnto: 2))
        rig.desk.host.show(.starting(.pushToTalk))
        #expect(rig.desk.host.drawnDisplays == [2])
        #expect(!rig.host.field.canBecomeKey)
      }

      /// In a full-screen app the word can be where the Dock has its room.
      @Test(arguments: [(50.0, 32.0), (10, 10), (50, 50), (85, 67), (955, 955)])
      func `near the display's edge the capsule stays on it and off the line being typed`(
        word: Double, caret: Double
      ) throws {
        let rig = Rig()
        rig.addDock()
        let caret = Rig.line(x: 600, y: caret)
        rig.host.show("Ikei", heardAs: "ikeji", at: WordSpot(word: Rig.line(y: word), caret: caret))
        let capsule = try #require(rig.capsule)
        #expect(Rig.frame.contains(capsule))
        #expect(capsule.maxY <= caret.minY || capsule.minY >= caret.maxY)
      }

      /// The line being typed fills the display, or the word is off it.
      @Test(arguments: [(400.0, 982.0), (-100, 18)])
      func `an offer without a place at its word shows in the pill`(word: Double, caretHeight: Double) throws
      {
        let rig = Rig()
        let spot = WordSpot(word: Rig.line(y: word), caret: Rig.line(y: 0, height: caretHeight))
        rig.host.show("Ikei", heardAs: "ikeji", at: spot)
        #expect(rig.capsule == nil)
        #expect(rig.desk.host.shownOffer != nil)

        rig.show(at: .word)
        #expect(rig.capsule != nil)
        #expect(rig.desk.host.shownOffer == nil)
        rig.host.move(to: spot)
        #expect(rig.capsule == nil)
        #expect(rig.desk.host.shownOffer != nil)
      }

      @Test func `a word that goes out of sight while it is typed keeps its text and keys`() async throws {
        let rig = Rig()
        rig.show(at: .word)
        try await rig.edit()
        try rig.type("IKEA")
        let capsule = rig.capsule
        rig.host.move(to: WordSpot(word: Rig.line(y: -100), caret: nil))
        #expect(rig.capsule == capsule)
        #expect(rig.host.field.canBecomeKey)
        try rig.press(Self.enter)
        try await rig.answered([.edit, .add("IKEA")])
        #expect(rig.desk.host.shownOffer != nil)
      }

      @Test(arguments: [0.0, 1462], [false, true])
      func `at the screen's edge the capsule grows for typing without a jump`(x: Double, reduceMotion: Bool)
        async throws
      {
        let rig = Rig(reduceMotion: reduceMotion)
        PillStageRig.atRest {
          rig.host.show("C", heardAs: "si", at: WordSpot(word: Rig.line(x: x, y: 400), caret: nil))
        }
        let start = try #require(rig.capsule)
        var jump = 0.0
        rig.host.click(.word)
        try await PillStageRig.until("the capsule is wide") {
          let now = try #require(rig.capsule)
          jump = max(jump, abs(x == 0 ? now.minX - start.minX : now.maxX - start.maxX))
          return now.width == rig.host.capsule.model.drawing.width && now.width > start.width
        }
        #expect(jump < 0.01)
      }

      @Test func `VoiceOver hears of an offer once it shows, not while a dictation covers the pill`()
        async throws
      {
        let rig = Rig()
        rig.desk.host.show(.starting(.pushToTalk))
        rig.show(at: .pill)
        #expect(rig.announcements.isEmpty)
        rig.desk.host.show(.idle)
        #expect(rig.announcements == ["Add Ikei?"])
        try await rig.edit()
        try rig.press(Self.escape)
        #expect(rig.announcements == ["Add Ikei?"])
        rig.show("Vercel", at: .word)
        #expect(rig.announcements == ["Add Ikei?", "Add Vercel?"])
      }

      @Test(arguments: Place.allCases)
      func `hiding closes the field and lets the pointer through`(place: Place) async throws {
        let rig = Rig()
        rig.show(at: place)
        try await rig.edit()
        rig.host.hide()
        #expect(!rig.host.field.canBecomeKey)
        #expect(try rig.panel(place).ignoresMouseEvents)
        #expect(rig.answers == [.edit])
      }

      @Test(arguments: Place.allCases)
      func `the field stays on the word while the offer grows for typing`(place: Place) async throws {
        let rig = Rig(reduceMotion: false)
        rig.show("C", at: place)
        let start = try #require(rig.host.highlight).minX
        rig.host.click(.word)
        // The offer widens around its middle, by half of what the word grows.
        let grown = OfferForm.typingWidth - OfferLine(WordOffer(heard: "", word: "C"), in: .capsule).wordWidth
        try await PillStageRig.until("the word is at rest") {
          start - (rig.host.highlight?.minX ?? start) == grown / 2
        }
        let highlight = try #require(rig.host.highlight)
        #expect(rig.host.field.textFrame.minX == highlight.minX + OfferForm.wordInset - 2)
        #expect(rig.host.field.textFrame.width == highlight.width - 2 * (OfferForm.wordInset - 2))
      }

      @Test func `a host that goes takes its capsule off the screen`() async throws {
        weak var panel: NSPanel?
        autoreleasepool {
          let desk = PillHostTests.Desk(reduceMotion: true)
          let host = WordOfferHost(
            pill: desk.host, displays: { desk.displays }, pointer: { desk.pointer }, takesKeys: false,
            reduceMotion: true)
          PillStageRig.atRest { host.show("Ikei", heardAs: "ikeji", at: Rig.spot) }
          panel = host.capsule.panel
          #expect(panel?.isVisible == true)
          host.hide(atOnce: true)
        }
        for _ in 0..<100 where panel != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(panel == nil)
      }

      /// The brightest pixel of the old word and of the arrow, as drawn on the black capsule.
      @Test(arguments: [OfferForm.capsule, .pill])
      func `Increase Contrast makes the old word and the arrow readable`(form: OfferForm) throws {
        let line = OfferLine(WordOffer(heard: "ikeji", word: "Ikei"), in: form)
        let view = OfferLineView(line: line, isStill: true, actions: OfferActions())
          .environment(\.increasesOfferContrast, true).background(Color(nsColor: .black))
        let window = PillStageRig.window(view, appearance: .darkAqua)
        defer { window.close() }
        let image = try PillStageRig.capture(window)
        let arrow = form.lead + line.heardWidth + OfferForm.gap
        for part in [form.lead..<arrow - OfferForm.gap, arrow..<arrow + OfferForm.arrowWidth] {
          var light: CGFloat = 0
          for x in Int(part.lowerBound * 2)..<Int(part.upperBound * 2) {
            for y in 0..<image.pixelsHigh {
              light = max(light, image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 0)
            }
          }
          // WCAG AAA is 7:1, which on black is an sRGB value of 0.59.
          #expect(light > 0.59)
        }
      }

      @Test func `the capsule reports the pointer and takes it only on its shape`() throws {
        let rig = Rig()
        rig.show(at: .word)
        let panel = try rig.panel(.word)
        #expect(panel.ignoresMouseEvents)
        let middle = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        rig.desk.pointer = middle
        rig.host.pointerMoved()
        #expect(!panel.ignoresMouseEvents)
        rig.desk.pointer = CGPoint(x: middle.x, y: middle.y + OfferForm.capsule.height)
        rig.host.pointerMoved()
        #expect(panel.ignoresMouseEvents)
        #expect(rig.answers == [.hover(true), .hover(false)])
      }

      @Test func `the pill reports the pointer on its offer`() async throws {
        let rig = Rig()
        rig.show(at: .pill)
        let panel = try rig.panel(.pill)
        let pill = try #require(rig.desk.host.shapes[1]?.pill)
        rig.desk.pointer = panel.onScreen(pill).center
        rig.desk.host.pointerMoved()
        #expect(rig.answers == [.hover(true)])
        rig.desk.pointer.y -= 200
        rig.desk.host.pointerMoved()
        try await rig.answered([.hover(true), .hover(false)])
      }

      @Test func `the capsule follows the word and ends as a check in the same place`() throws {
        let rig = Rig()
        rig.show(at: .word)
        let before = try rig.panel(.word).frame
        let moved = Rig.spot.word.offsetBy(dx: 30, dy: -40)
        rig.host.move(to: WordSpot(word: moved, caret: nil))
        let after = try rig.panel(.word).frame
        #expect(after == before.offsetBy(dx: 30, dy: -40))
        rig.host.check()
        #expect(try rig.panel(.word).frame == after)
        #expect(rig.host.capsule.model.drawing.isAdded)
      }
    }
  }

  extension CGRect {
    fileprivate var center: CGPoint { CGPoint(x: midX, y: midY) }
  }

  struct OfferLineTests {
    @Test(arguments: [OfferForm.capsule, .pill], WordOffer.samples.map(\.offer))
    func `a long word leaves room for Add, and the whole offer fits its canvas`(
      form: OfferForm, offer: WordOffer
    ) {
      let line = OfferLine(offer, in: form)
      #expect(line.heardWidth <= OfferForm.heardLimit)
      #expect(line.wordWidth <= OfferForm.wordLimit)
      let canvas = form == .pill ? OverlayMetrics.pillCanvas : WordCapsuleView.canvas
      #expect(line.width + 2 * OverlayMetrics.pillShadowRadius <= canvas.width)
    }

    @Test(arguments: [OfferForm.capsule, .pill])
    func `the line has room for the old word`(form: OfferForm) {
      let short = OfferLine(WordOffer(heard: "si", word: "Vercel"), in: form)
      let long = OfferLine(WordOffer(heard: "wersel", word: "Vercel"), in: form)
      #expect(short.heardWidth > 0)
      #expect(long.width - short.width == long.heardWidth - short.heardWidth)
      #expect(long.width > short.width)
    }
  }
#endif
