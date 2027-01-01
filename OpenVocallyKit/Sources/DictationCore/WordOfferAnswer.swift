#if FEATURE_LEARN_FROM_EDITS
  /// What the person did with an offered word.
  public enum WordOfferAnswer: Sendable, Equatable, Wordless {
    /// The pointer came onto the offer or left it.
    case hover(Bool)
    /// The word has the keyboard until `cancelEdit` or `add`.
    case edit
    case cancelEdit
    /// The word as offered or as typed. Answer with the offer's check once it is saved, or hide it.
    case add(String)
  }
#endif
