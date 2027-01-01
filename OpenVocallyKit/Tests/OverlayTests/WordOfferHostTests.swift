#if FEATURE_LEARN_FROM_EDITS
  import AppKit
  import DictationCore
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
        static let spot = WordSpot(
          word: CGRect(x: -39_500, y: -39_500, width: 50, height: 18), caret: nil)

        init(reduceMotion: Bool = true) {
          let desk = PillHostTests.Desk(reduceMotion: reduceMotion)
          self.desk = desk
          host = WordOfferHost(
            pill: desk.host, displays: { desk.displays }, pointer: { desk.pointer }, takesKeys: false,
            reduceMotion: reduceMotion)
          host.onAnswer = { [weak self] in self?.answers.append($0) }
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
            rig.click(.add)
            try await rig.answered([.edit, .cancelEdit, .add("Ikei")])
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
      #expect(line.wordWidth <= form.wordLimit)
      let canvas = form == .pill ? OverlayMetrics.pillCanvas : WordCapsuleView.canvas
      #expect(line.width + 2 * OverlayMetrics.pillShadowRadius <= canvas.width)
    }
  }
#endif
