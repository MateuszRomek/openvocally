#if FEATURE_LEARN_FROM_EDITS
  import CoreGraphics

  /// Where the corrected word stands in the other app, in global screen points.
  public struct WordSpot: Sendable, Equatable {
    let word: CGRect
    /// The capsule keeps this whole line free, because it is the one being typed.
    let caret: CGRect?

    public init(word: CGRect, caret: CGRect?) {
      self.word = word
      self.caret = caret
    }
  }

  /// Where the capsule goes: under the word, or above it when the line under it is being typed or
  /// the screen ends there.
  struct CapsulePlace: Equatable {
    static let gap: CGFloat = 5
    private static let margin: CGFloat = 8

    /// In global screen points.
    let rect: CGRect
    let isUnder: Bool

    /// `screen` is the part without the menu bar and the Dock.
    init(at spot: WordSpot, width: CGFloat, on screen: CGRect) {
      let height = OfferForm.capsule.height
      let x = min(
        max(spot.word.midX - width / 2, screen.minX + Self.margin), screen.maxX - width - Self.margin)
      func under(_ line: CGRect) -> CapsulePlace {
        Self(
          rect: CGRect(x: x, y: line.minY - Self.gap - height, width: width, height: height), isUnder: true)
      }
      func above(_ line: CGRect) -> CapsulePlace {
        Self(rect: CGRect(x: x, y: line.maxY + Self.gap, width: width, height: height), isUnder: false)
      }
      func fits(_ place: CapsulePlace) -> Bool {
        guard screen.contains(place.rect) else { return false }
        guard let caret = spot.caret else { return true }
        return place.rect.maxY <= caret.minY || place.rect.minY >= caret.maxY
      }
      // Past the line being typed is the last resort, when that line is next to the word and the
      // screen ends on the word's other side.
      let both = spot.caret.map(spot.word.union) ?? spot.word
      let places = [under(spot.word), above(spot.word), under(both), above(both)]
      self = places.first(where: fits) ?? places[0]
    }

    private init(rect: CGRect, isUnder: Bool) {
      self.rect = rect
      self.isUnder = isUnder
    }
  }
#endif
