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

    /// At rest, in global screen points.
    let rect: CGRect
    let isUnder: Bool
    /// The panel's frame. It is the same at every width, so the capsule can grow without a jump.
    let canvas: CGRect
    private let line: Line

    /// Where a capsule's middle can be: at the word's, but inside the screen's edges.
    private struct Line: Equatable {
      let word: CGFloat
      let area: CGRect

      func middle(at width: CGFloat) -> CGFloat {
        let room = margin + width / 2
        return min(max(word, area.minX + room), area.maxX - room)
      }
    }

    /// nil when every place leaves the display or covers the line being typed.
    init?(at spot: WordSpot, width: CGFloat, on display: ScreenGeometry) {
      // A full-screen app has words where the Dock and the menu bar are in other Spaces.
      let area = display.visibleFrame.contains(spot.word) ? display.visibleFrame : display.frame
      let line = Line(word: spot.word.midX.rounded(), area: area)
      let height = OfferForm.capsule.height
      let x = line.middle(at: width) - width / 2
      func under(_ line: CGRect) -> (rect: CGRect, isUnder: Bool) {
        (CGRect(x: x, y: line.minY - Self.gap - height, width: width, height: height), true)
      }
      func above(_ line: CGRect) -> (rect: CGRect, isUnder: Bool) {
        (CGRect(x: x, y: line.maxY + Self.gap, width: width, height: height), false)
      }
      func fits(_ rect: CGRect) -> Bool {
        guard area.contains(rect) else { return false }
        guard let caret = spot.caret else { return true }
        return rect.maxY <= caret.minY || rect.minY >= caret.maxY
      }
      // Past the line being typed is the last resort, when that line is next to the word and the
      // screen ends on the word's other side.
      let both = spot.caret.map(spot.word.union) ?? spot.word
      let places = [under(spot.word), above(spot.word), under(both), above(both)]
      guard let place = places.first(where: { fits($0.rect) }) else { return nil }
      (rect, isUnder) = place
      self.line = line
      let size = WordCapsuleView.canvas
      canvas = CGRect(
        x: min(max(line.word - size.width / 2, area.minX), area.maxX - size.width),
        y: (rect.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    /// From the middle of `canvas` to the capsule's while it is `width` wide.
    func offset(at width: CGFloat) -> CGFloat { line.middle(at: width) - canvas.midX }
  }
#endif
