import AppKit
import DictationCore
import NaturalLanguage
import VocabularyCore
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary")

/// The macOS spelling dictionaries. Apple does not say that `NSSpellChecker` is safe off the main
/// thread, and the app's text fields share its one instance, so each word is looked up on the main
/// actor. This actor keeps the answers and asks only for new words.
actor SystemDictionary: WordDictionary {
  private static let polish = ["pl"]
  private static let english = ["en", "en_GB"]
  /// In a shorter text the guess of a third language is chance.
  private static let fewestWordsToGuess = 4

  /// By language, then by word.
  private var answers: [String: [String: Bool]] = [:]
  private var installed: Set<String> = []

  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion> {
    let isLong = text.split(whereSeparator: \.isWhitespace).count >= Self.fewestWordsToGuess
    let end = ContinuousClock.now + patience
    // Without a dictionary nothing tells the language's words from misheard terms.
    guard !questions.isEmpty, let language = await otherLanguage(of: isLong ? text : "", until: end),
      language?.dictionaries.isEmpty != true
    else { return questions }
    return await lookUp(questions, in: language, until: end)
  }

  func answers(
    to questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> (ordinary: Set<WordQuestion>, language: OtherLanguage?) {
    let end = ContinuousClock.now + patience
    guard let language = await otherLanguage(of: text, until: end) else { return (questions, nil) }
    return (await lookUp(questions, in: language, until: end), language)
  }

  private func lookUp(
    _ questions: Set<WordQuestion>, in language: OtherLanguage?, until end: ContinuousClock.Instant
  ) async -> Set<WordQuestion> {
    let isDone: Void? = await withDeadline(end - .now) {
      for question in questions where await self.isOrdinary(question, in: language) == nil {
        for (word, languages) in await self.lookups(for: question, in: language) {
          await self.ask(word, in: languages)
        }
      }
    }
    if isDone == nil { logger.notice("The spelling dictionary did not answer in time") }
    return questions.filter { isOrdinary($0, in: language) ?? true }
  }

  private func lookups(for question: WordQuestion, in language: OtherLanguage?) -> [(String, [String])] {
    switch question.language {
    case .polish: [(question.word, Self.polish)]
    case .notEnglish: [(question.word, Self.english)]
    case .any where language?.dictionaries.isEmpty == true:
      installed.flatMap { [(question.word.lowercased(), [$0]), (question.word, [$0])] }
    // A dictation mixes the two.
    case .any: [(question.word, Self.polish + Self.english + (language?.dictionaries ?? []))]
    }
  }

  /// Nil when a dictionary that could know the word has not been asked.
  private func isOrdinary(_ question: WordQuestion, in language: OtherLanguage?) -> Bool? {
    let lookups = lookups(for: question, in: language)
    let known = lookups.map { isKnown($0, in: $1) }
    guard let only = known.first, known.count == 1 else {
      // Most dictionaries have the common names, and not in lowercase.
      let names = stride(from: 0, to: known.count, by: 2).count {
        known[$0] == false && known[$0 + 1] == true
      }
      return known.contains(nil) ? nil : names > 2
    }
    return question.language == .notEnglish ? only.map { !$0 } : only
  }

  private func isKnown(_ word: String, in languages: [String]) -> Bool? {
    let known = languages.map { language in
      let isRight = answers[language]?[word]
      guard isRight == true else { return isRight }
      let letters = Self.letters(of: word).map { answers[language]?[$0] }
      return letters.contains(true) ? false : letters.contains(nil) ? nil : true
    }
    return known.contains(true) ? true : known.contains(nil) ? nil : false
  }

  /// A dictionary calls a word right when it lacks a letter of it, and one without words, which macOS
  /// lists too, calls everything right. Such a dictionary calls these right.
  private static func letters(of word: String) -> [String] {
    Set(word.lowercased()).filter(\.isLetter).map { "q\($0)q" }
  }

  /// One main actor job per lookup, so a long list never holds up a frame.
  private func ask(_ word: String, in languages: [String]) async {
    for language in languages where isKnown(word, in: languages) != true {
      for text in [word] + Self.letters(of: word)
      where isKnown(word, in: [language]) == nil && answers[language]?[text] == nil {
        guard !Task.isCancelled else { return }
        answers[language, default: [:]][text] = await Self.knows(text, in: language)
      }
    }
  }

  // MARK: The language

  /// The language of `text` when it is neither Polish nor English. Nil when that is not known in time.
  private func otherLanguage(
    of text: String, until end: ContinuousClock.Instant
  ) async -> OtherLanguage?? {
    await withDeadline(end - .now) { await self.otherLanguage(of: text) }
  }

  private func otherLanguage(of text: String) async -> OtherLanguage? {
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    guard let (guess, share) = recognizer.languageHypotheses(withMaximum: 1).first, guess != .polish,
      guess != .english
    else { return nil }
    if installed.isEmpty { installed = await Self.installedLanguages() }
    // A few words show whether a dictionary is the right one.
    let words = text.lowercased().split { !$0.isLetter }.prefix(12).map(String.init)
    func known(in languages: [String]) async -> Int {
      for word in words { await ask(word, in: languages) }
      return words.count { isKnown($0, in: languages) == true }
    }
    let dictionaries = Self.dictionaries(for: [guess.rawValue], among: installed)
    let own = await known(in: dictionaries)
    let polishOrEnglish = await known(in: Self.polish + Self.english)
    if text.split(whereSeparator: \.isWhitespace).count < Self.fewestWordsToGuess {
      // So few words are Polish or English unless they show that they are not.
      let isForeign = text.lowercased().contains {
        $0.isLetter && !$0.isASCII && !"ąćęłńóśźż".contains($0)
      }
      if own <= polishOrEnglish, !isForeign { return nil }
    } else if share < 0.8, polishOrEnglish * 2 >= words.count {
      // A lower share is a guess: "Hostujemy to na Netlify" is Slovak for one half.
      return nil
    }
    // macOS takes a language that it does not know for a similar one: Latvian for Dutch.
    return own * 2 >= words.count
      ? OtherLanguage(code: guess.rawValue, dictionaries: dictionaries)
      : OtherLanguage(code: "und", dictionaries: [])
  }

  /// macOS has some languages only by region: a guess of `pt` means `pt_BR` and `pt_PT`.
  static func dictionaries(for languages: [String], among installed: Set<String>) -> [String] {
    let codes = Set(languages.map(code(of:)))
    return installed.filter { codes.contains(code(of: $0)) }.sorted()
  }

  private static func code(of language: String) -> Locale.LanguageCode? {
    Locale.Language(identifier: language).languageCode
  }

  // MARK: macOS

  @MainActor private static func installedLanguages() -> Set<String> {
    Set(NSSpellChecker.shared.availableLanguages)
  }

  @MainActor private static func knows(_ word: String, in language: String) -> Bool {
    NSSpellChecker.shared.checkSpelling(
      of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
    ).location == NSNotFound
  }
}
