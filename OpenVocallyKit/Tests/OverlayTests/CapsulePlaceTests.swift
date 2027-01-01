#if FEATURE_LEARN_FROM_EDITS
  import CoreGraphics
  import DictationCore
  import OverlayCore
  import Testing

  @testable import Overlay

  struct CapsulePlaceTests {
    static let screen = CGRect(x: 0, y: 80, width: 1512, height: 870)
    static let display = ScreenGeometry(
      frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visibleFrame: screen)
    /// The widest line there is.
    static let width = WordOffer.samples.map { OfferLine($0.offer, in: .capsule).width }.max() ?? 0

    static func place(_ word: CGRect, caret: CGRect? = nil, width: CGFloat = width) throws -> CapsulePlace {
      try #require(CapsulePlace(at: WordSpot(word: word, caret: caret), width: width, on: display))
    }

    static func line(_ y: CGFloat, x: CGFloat = 400) -> CGRect { CGRect(x: x, y: y, width: 50, height: 18) }

    @Test func `it sits under the middle of the word, also with the caret on the word's line`() throws {
      for caret in [nil, Self.line(400, x: 700)] {
        let place = try Self.place(Self.line(400), caret: caret)
        #expect(place.isUnder)
        #expect(place.rect == CGRect(x: 425 - Self.width / 2, y: 400 - 5 - 28, width: Self.width, height: 28))
      }
    }

    @Test(arguments: [
      (CGRect(x: 400, y: 400, width: 50, height: 18), CGRect(x: 900, y: 382, width: 0, height: 18)),
      (CGRect(x: 400, y: 85, width: 50, height: 18), nil),
    ])
    func `it goes above when the next line is being typed or the screen ends`(word: CGRect, caret: CGRect?)
      throws
    {
      let place = try Self.place(word, caret: caret)
      #expect(!place.isUnder)
      #expect(place.rect.minY == word.maxY + 5)
    }

    /// The word on the first line under the menu bar or the last above the Dock, the caret beside it.
    @Test(arguments: [(930.0, 912.0), (82.0, 100.0)])
    func `it never covers the line being typed, also at the screen's edge`(word: Double, caret: Double) throws
    {
      let caret = Self.line(caret)
      let place = try Self.place(Self.line(word), caret: caret)
      #expect(Self.screen.contains(place.rect))
      #expect(place.rect.maxY <= caret.minY || place.rect.minY >= caret.maxY)
    }

    @Test(arguments: [0.0, 1462], WordOffer.samples.map(\.offer))
    func `it stays inside the screen and its canvas beside the screen's edges`(x: Double, offer: WordOffer)
      throws
    {
      let width = OfferLine(offer, in: .capsule).width
      let place = try Self.place(Self.line(400, x: x), width: width)
      #expect(Self.screen.contains(place.rect))
      #expect(place.canvas.contains(place.rect))
      #expect(place.canvas.midX + place.offset(at: width) == place.rect.midX)
    }
  }
#endif
