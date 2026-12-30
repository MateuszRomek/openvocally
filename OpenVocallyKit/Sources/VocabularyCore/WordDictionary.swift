/// Tells ordinary words from misheard terms.
public protocol WordDictionary: Sendable {
  /// The `questions` whose word is ordinary, which are all about `text`. A question the dictionary cannot
  /// answer within `patience` is among them, because the corrector leaves ordinary words alone.
  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion>
}

extension WordDictionary {
  /// Whether each word of `phrase`, which stands in `text`, is an ordinary one.
  public func knowsEveryWord(of phrase: String, in text: String, patience: Duration) async -> Bool {
    let phrase = Correction.Objection(Word.words(in: phrase[...]))
    let questions = phrase.words.reduce(into: Set()) { $0.formUnion($1) }
    return phrase.holds(await ordinary(among: questions, in: text, patience: patience))
  }
}

public struct WordQuestion: Sendable, Hashable {
  public enum Language: Sendable {
    /// Any language of a dictation.
    case any
    case polish
    /// English, or the language of a text that is neither English nor Polish.
    case notPolish
    /// Any but English: the word is not an English one.
    case notEnglish
  }

  public let word: String
  public let language: Language

  public init(_ word: String, in language: Language = .any) {
    self.word = word
    self.language = language
  }
}
