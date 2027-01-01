/// Tells ordinary words from misheard terms.
public protocol WordDictionary: Sendable {
  /// The `questions` whose word is ordinary, which are all about `text`. A question the dictionary cannot
  /// answer within `patience` is among them, because the corrector leaves ordinary words alone.
  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion>

  #if FEATURE_LEARN_FROM_EDITS
    /// Nil for Polish and English, and when the language is not certain.
    func otherLanguage(of text: String) async -> OtherLanguage?
    /// The questions whose word is an ordinary one in `language` or in English.
    func ordinary(
      among questions: Set<WordQuestion>, in language: OtherLanguage, patience: Duration
    ) async -> Set<WordQuestion>
  #endif
}

#if FEATURE_LEARN_FROM_EDITS
  extension WordDictionary {
    public func otherLanguage(of text: String) async -> OtherLanguage? { nil }
    public func ordinary(
      among questions: Set<WordQuestion>, in language: OtherLanguage, patience: Duration
    ) async -> Set<WordQuestion> { questions }
  }

  /// A language that is neither Polish nor English.
  public struct OtherLanguage: Sendable {
    /// The ISO 639 code.
    let code: String
    /// Without one nothing tells its ordinary words from misheard names.
    public let dictionaries: [String]

    public init(code: String, dictionaries: [String]) {
      self.code = code
      self.dictionaries = dictionaries
    }

    /// The Romance and Germanic languages have none for names but an `s`.
    var hasEndings: Bool {
      !["fr", "es", "it", "pt", "ca", "de", "nl", "sv", "da", "nb", "nn", "no"].contains(code)
    }
  }
#endif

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
