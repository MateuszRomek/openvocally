#if FEATURE_LEARN_FROM_EDITS
  import CoreGraphics

  /// Where the corrected word stands in the other app, in global screen points.
  public struct WordSpot: Sendable, Equatable {
    public let word: CGRect
    /// The capsule keeps this whole line free, because it is the one being typed.
    public let caret: CGRect?

    public init(word: CGRect, caret: CGRect?) {
      self.word = word
      self.caret = caret
    }
  }
#endif
