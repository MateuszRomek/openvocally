#if FEATURE_LEARN_FROM_EDITS
  import CoreGraphics
  import DictationCore
  import Foundation
  import Testing

  @testable import EditLearning

  /// Where a word is, as the app says it.
  struct OpenFieldTests {
    /// The spot of the last `word`, from the top of the main display as the fake app has it.
    private func spot(of word: String, in field: FakeApps.Field) throws -> (word: CGRect, caret: CGRect?)? {
      let apps = FakeApps()
      apps[1] = field
      let open = try OpenField(FakeApps.element(1), in: apps)
      let text = try open.read()
      let range = try #require(text.string.range(of: word, options: .backwards))
      let height = CGDisplayBounds(CGMainDisplayID()).height
      func flipped(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
      }
      return try open.spot(of: range, in: text).map { (flipped($0.word), $0.caret.map(flipped)) }
    }

    @Test func `the field says where the word and the word being typed are`() throws {
      let spot = try #require(try spot(of: "Vercel", in: FakeApps.Field(text: "na Vercel jutro", caret: 15)))
      #expect(spot.word == CGRect(x: 130, y: 200, width: 60, height: 16))
      #expect(spot.caret == CGRect(x: 200, y: 200, width: 50, height: 16))
    }

    @Test func `a rich editor says it for the pieces of its text`() throws {
      let text = "na Vercel\ni Vercel"
      var field = FakeApps.Field(text: text, caret: 0, pieces: ["na Vercel", "i Vercel"], saysPlaces: false)
      #expect(try spot(of: "Vercel", in: field)?.word == CGRect(x: 120, y: 216, width: 60, height: 16))
      // One of the two can't be found, so nobody knows which one is left.
      field.pieces = ["na Ver", "i Vercel"]
      #expect(try spot(of: "Vercel", in: field) == nil)
    }

    @Test func `an app that stops answering is not asked for the rest of its pieces`() throws {
      let apps = FakeApps()
      apps[1] = FakeApps.Field(
        text: "Vercel", pieces: Array(repeating: "na", count: 50) + ["Vercel"], saysPlaces: false,
        pieceFailure: .busy)
      let open = try OpenField(FakeApps.element(1), in: apps)
      let text = try open.read()
      #expect(throws: ReadFailure.busy) {
        try open.spot(of: text.string.startIndex..<text.string.endIndex, in: text)
      }
      #expect(apps.questions.count { $0.piece != nil } == 1)
      #expect(apps.questions.last?.piece != nil)
    }

    @Test func `a search of many slow pieces ends, and a few slow ones are found`() throws {
      func search(after pieces: Int) throws -> WordSpot? {
        let apps = FakeApps()
        apps[1] = FakeApps.Field(
          text: "Vercel", pieces: Array(repeating: "na", count: pieces) + ["Vercel"], saysPlaces: false,
          frame: CGRect(x: 100, y: 200, width: 600, height: 4000), pieceDelay: 0.01)
        let open = try OpenField(FakeApps.element(1), in: apps)
        let text = try open.read()
        return try open.spot(of: text.string.startIndex..<text.string.endIndex, in: text)
      }
      #expect(try search(after: 3) != nil)
      let start = ContinuousClock.now
      #expect(throws: ReadFailure.busy) { try search(after: 97) }
      #expect(ContinuousClock.now - start < .seconds(1.5))
    }

    @Test func `a non-breaking space and a curly quote in the app change nothing`() throws {
      let field = FakeApps.Field(text: "na\u{a0}Vercel\u{2019}s", caret: 0)
      #expect(try spot(of: "Vercel's", in: field)?.word.minX == 130)
    }

    @Test func `the place of the whole field is refused`() throws {
      #expect(try spot(of: "Vercel", in: FakeApps.Field(text: "Vercel", answersWhole: true)) == nil)
    }

    @Test func `a word that is scrolled out of the field has no spot`() throws {
      let field = FakeApps.Field(text: "Vercel", origin: CGPoint(x: 100, y: 180))
      #expect(try spot(of: "Vercel", in: field) == nil)
    }
  }
#endif
