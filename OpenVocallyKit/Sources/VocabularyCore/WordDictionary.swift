/// Tells ordinary words from misheard terms.
public protocol WordDictionary: Sendable {
  /// The `questions` whose word is ordinary, which are all about `text`. A question the dictionary cannot
  /// answer within `patience` is among them, because the corrector leaves ordinary words alone.
  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion>

  #if FEATURE_LEARN_FROM_EDITS
    /// The questions whose word is an ordinary one in the language of `text` or in English, and that
    /// language. Nil stands for Polish, English and a language that is not certain.
    func answers(
      to questions: Set<WordQuestion>, in text: String, patience: Duration
    ) async -> (ordinary: Set<WordQuestion>, language: OtherLanguage?)
  #endif
}

#if FEATURE_LEARN_FROM_EDITS
  extension WordDictionary {
    public func answers(
      to questions: Set<WordQuestion>, in text: String, patience: Duration
    ) async -> (ordinary: Set<WordQuestion>, language: OtherLanguage?) {
      (await ordinary(among: questions, in: text, patience: patience), nil)
    }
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
