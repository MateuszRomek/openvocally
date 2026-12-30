/// Tells ordinary words from misheard terms.
public protocol WordDictionary: Sendable {
  /// The `questions` whose word is ordinary, which are all about `text`. A word the dictionary cannot
  /// answer for within `patience` counts as ordinary, because the corrector leaves ordinary words alone.
  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion>
}

public struct WordQuestion: Sendable, Hashable {
  public enum Language: Sendable {
    /// Any language of a dictation.
    case any
    case polish
    /// English, or the language of a text that is neither English nor Polish.
    case notPolish
  }

  public let word: String
  public let language: Language

  public init(_ word: String, in language: Language = .any) {
    self.word = word
    self.language = language
  }
}
