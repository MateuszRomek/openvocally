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
  /// Spanish is often taken for Catalan first, so a second guess counts too.
  private static let leastConfidence = 0.1

  /// By language, then by word.
  private var answers: [String: [String: Bool]] = [:]
  private var installed: Set<String>?

  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion> {
    guard !questions.isEmpty else { return [] }
    let guesses = Self.otherLanguages(of: text)
    let answer = await withDeadline(patience) { await self.lookUp(questions, guesses: guesses) }
    if let answer { return answer }
    logger.notice("The spelling dictionary did not answer in time")
    guard let others = others(for: guesses) else { return questions }
    return questions.filter { isOrdinary($0, orIn: others) ?? true }
  }

  /// The dictionaries for the languages in `guesses`. Nil when they are not known yet, or when there are
  /// none for a guess: then nothing tells the language's words from misheard terms.
  private func others(for guesses: [String]) -> [String]? {
    guard let installed else { return nil }
    let others = Self.dictionaries(for: guesses, among: installed)
    return others.isEmpty && !guesses.isEmpty ? nil : others
  }

  /// One main actor job per lookup, so a long list never holds up a frame.
  private func lookUp(_ questions: Set<WordQuestion>, guesses: [String]) async -> Set<WordQuestion> {
    if installed == nil { installed = await Self.installedLanguages() }
    guard let others = others(for: guesses) else { return questions }
    for question in questions {
      for language in Self.languages(of: question) + others
      where isOrdinary(question, orIn: others) == nil && answers[language]?[question.word] == nil {
        guard !Task.isCancelled else { return questions }
        answers[language, default: [:]][question.word] = await Self.knows(question.word, in: language)
      }
    }
    return questions.filter { isOrdinary($0, orIn: others) ?? true }
  }

  private static func languages(of question: WordQuestion) -> [String] {
    switch question.language {
    // A dictation mixes the two.
    case .any: polish + english
    case .polish: polish
    case .notEnglish: english
    }
  }

  /// Nil when a dictionary that could know the word has not been asked.
  private func isOrdinary(_ question: WordQuestion, orIn others: [String]) -> Bool? {
    let languages = Self.languages(of: question)
    return question.language == .notEnglish
      ? isKnown(question.word, in: languages).map { !$0 } : isKnown(question.word, in: languages + others)
  }

  private func isKnown(_ word: String, in languages: [String]) -> Bool? {
    let known = languages.map { answers[$0]?[word] }
    return known.contains(true) ? true : known.contains(nil) ? nil : false
  }

  /// macOS has some languages only by region: a guess of `pt` means `pt_BR` and `pt_PT`.
  static func dictionaries(for languages: [String], among installed: Set<String>) -> [String] {
    let codes = Set(languages.map(code(of:)))
    return installed.filter { codes.contains(code(of: $0)) }.sorted()
  }

  private static func code(of language: String) -> Locale.LanguageCode? {
    Locale.Language(identifier: language).languageCode
  }

  @MainActor private static func installedLanguages() -> Set<String> {
    Set(NSSpellChecker.shared.availableLanguages)
  }

  @MainActor private static func knows(_ word: String, in language: String) -> Bool {
    NSSpellChecker.shared.checkSpelling(
      of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
    ).location == NSNotFound
  }

  /// The likely languages of a text that is neither Polish nor English.
  private static func otherLanguages(of text: String) -> [String] {
    guard text.split(whereSeparator: \.isWhitespace).count >= fewestWordsToGuess else { return [] }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    guard let best = recognizer.dominantLanguage, best != .polish, best != .english else { return [] }
    return recognizer.languageHypotheses(withMaximum: 3)
      .filter { $0.value >= leastConfidence && $0.key != .polish && $0.key != .english }
      .keys.map(\.rawValue).sorted()
  }
}

#if FEATURE_LEARN_FROM_EDITS
  // `ordinary` takes every likely language, so it leaves more words alone. An offer needs the one right one.
  extension SystemDictionary {
    func answers(
      to questions: Set<WordQuestion>, in text: String, patience: Duration
    ) async -> (ordinary: Set<WordQuestion>, language: OtherLanguage?) {
      let answers: (Set<WordQuestion>, OtherLanguage?)? = await withDeadline(patience) {
        guard let language = await self.otherLanguage(of: text) else {
          return (await self.ordinary(among: questions, in: text, patience: patience), nil)
        }
        return (await self.lookUp(questions, in: language), language)
      }
      return answers ?? (questions, nil)
    }

    private func otherLanguage(of text: String) async -> OtherLanguage? {
      let recognizer = NLLanguageRecognizer()
      recognizer.processString(text)
      guard let (guess, share) = recognizer.languageHypotheses(withMaximum: 1).first, guess != .polish,
        guess != .english
      else { return nil }
      // A few words show whether a dictionary is the right one.
      let words = text.lowercased().split { !$0.isLetter }.prefix(12).map(String.init)
      func known(in languages: [String]) async -> Int {
        var known = 0
        for word in words where await hasWord(word, in: languages) { known += 1 }
        return known
      }
      let dictionaries = Self.dictionaries(for: [guess.rawValue], among: await Self.installedLanguages())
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

    private func lookUp(
      _ questions: Set<WordQuestion>, in language: OtherLanguage
    ) async -> Set<WordQuestion> {
      let all = await Self.installedLanguages()
      var ordinary: Set<WordQuestion> = []
      for question in questions where !Task.isCancelled {
        let word = question.word
        let isOrdinary =
          if question.language == .notEnglish {
            await !hasWord(word, in: Self.english)
          } else if !language.dictionaries.isEmpty {
            await hasWord(word, in: Self.english + language.dictionaries)
          } else {
            await isCommonName(word, in: all)
          }
        if isOrdinary { ordinary.insert(question) }
      }
      return ordinary
    }

    /// Most dictionaries have the common names, and not in lowercase.
    private func isCommonName(_ word: String, in languages: Set<String>) async -> Bool {
      guard word != word.lowercased() else { return false }
      var count = 0
      for language in languages where await hasWord(word, in: [language]) {
        if await !hasWord(word.lowercased(), in: [language]) { count += 1 }
      }
      return count > 2
    }

    /// A dictionary calls a word right when it lacks a letter of it, and one without words, which macOS
    /// lists too, calls everything right.
    private func hasWord(_ word: String, in languages: [String]) async -> Bool {
      for language in languages where await isKnown(word, in: language) {
        var lacksLetter = false
        for letter in Set(word.lowercased()) where letter.isLetter && !lacksLetter {
          lacksLetter = await isKnown("q\(letter)q", in: language)
        }
        if !lacksLetter { return true }
      }
      return false
    }

    private func isKnown(_ word: String, in language: String) async -> Bool {
      if let answer = answers[language]?[word] { return answer }
      let answer = await Self.knows(word, in: language)
      answers[language, default: [:]][word] = answer
      return answer
    }
  }
#endif
