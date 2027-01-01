#if FEATURE_LEARN_FROM_EDITS
  /// A word the person fixed in the text just pasted, offered for the vocabulary.
  package struct WordOffer: Sendable, Equatable {
    package enum Step: Sendable {
      case offered
      /// A text field lies over the word.
      case editing
      /// Add was pressed. It looks like `offered`, and a second press does nothing.
      case saving
      case added
    }

    package let heard: String
    package var word: String
    package var step = Step.offered

    package init(heard: String, word: String) {
      self.heard = heard
      self.word = word
    }

    /// What VoiceOver says when it shows.
    package var question: String { "Add \(word)?" }
  }
#endif
