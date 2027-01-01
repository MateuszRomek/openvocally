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
  extension SystemDictionary {
    /// A lower share is a guess: "Hostujemy to na Netlify" is Slovak for one half.
    private static let leastCertainty = 0.5
    /// Enough words to see whether a dictionary is the right one.
    private static let longestSample = 12
    /// The ISO 639 code for a language without one.
    private static let unknownLanguage = "mis"

    func otherLanguage(of text: String) async -> OtherLanguage? {
      let recognizer = NLLanguageRecognizer()
      recognizer.processString(text)
      guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.key != .polish,
        best.key != .english
      else { return nil }
      let words = text.split { !$0.isLetter }.prefix(Self.longestSample).map { $0.lowercased() }
      guard text.split(whereSeparator: \.isWhitespace).count >= Self.fewestWordsToGuess else {
        return OtherLanguage(code: nil, hasDictionary: false)
      }
      guard best.value >= Self.leastCertainty else { return nil }
      let code = best.key.rawValue
      let own = await dictionaries(for: code)
      if own.isEmpty { return OtherLanguage(code: code, hasDictionary: false) }
      if await hasMost(of: words, in: own) { return OtherLanguage(code: code, hasDictionary: true) }
      // macOS takes a language that it does not know for a similar one: Latvian for Dutch.
      return await hasMost(of: words, in: Self.polish + Self.english)
        ? nil : OtherLanguage(code: Self.unknownLanguage, hasDictionary: false)
    }

    private func hasMost(of words: [String], in languages: [String]) async -> Bool {
      var count = 0
      for word in words {
        for language in languages where await hasWord(word, in: language) {
          count += 1
          break
        }
      }
      return count * 2 >= words.count
    }

    func knowledge(
      of words: Set<String>, in language: OtherLanguage, patience: Duration
    ) async -> WordKnowledge {
      let answer = await withDeadline(patience) { await self.lookUp(words, in: language) }
      if let answer { return answer }
      logger.notice("The spelling dictionary did not answer in time")
      var knowledge = WordKnowledge()
      knowledge.ordinary = words
      return knowledge
    }

    /// The installed dictionaries for a language, or one for each language. macOS also lists dictionaries
    /// without words, which call every word right.
    private func dictionaries(for code: String? = nil) async -> [String] {
      if installed == nil { installed = await Self.installedLanguages() }
      let all = (installed ?? []).sorted()
      let listed =
        code.map { Self.dictionaries(for: [$0], among: Set(all)) }
        ?? Dictionary(grouping: all, by: Self.code(of:)).values.compactMap(\.first)
      var found: [String] = []
      for language in listed where await !isKnown("qaq", in: language) { found.append(language) }
      return found
    }

    private func lookUp(_ words: Set<String>, in language: OtherLanguage) async -> WordKnowledge {
      let all = await dictionaries()
      let own = language.code == nil ? all : await dictionaries(for: language.code)
      var knowledge = WordKnowledge()
      for word in words {
        let lower = word.lowercased()
        for dictionary in Self.english where await hasWord(word, in: dictionary) {
          knowledge.english.insert(word)
        }
        // Without a dictionary of its own, a Cyrillic word can be one that the Russian dictionary has.
        let isLatin = word.unicodeScalars.allSatisfy { $0.value < 0x370 }
        for dictionary in Self.english + (own.isEmpty && !isLatin ? all : own) {
          if await hasWord(word, in: dictionary) { knowledge.ordinary.insert(word) }
          if await hasWord(lower, in: dictionary) { knowledge.ordinary.insert(word) }
        }
        guard word != lower else { continue }
        var languages: Set<Locale.LanguageCode?> = []
        for dictionary in own.isEmpty ? all : Self.english + own {
          guard await hasWord(word, in: dictionary), await !hasWord(lower, in: dictionary) else { continue }
          // A word that can end a compound, as "Haupttermin" does, is a noun.
          if Self.code(of: dictionary) == .german, await hasWord("Haupt" + lower, in: dictionary) {
            knowledge.nouns.insert(word)
            knowledge.ordinary.insert(word)
          } else {
            languages.insert(Self.code(of: dictionary))
          }
        }
        if !languages.isEmpty { knowledge.names.insert(word) }
        if languages.count > 1 { knowledge.commonNames.insert(word) }
      }
      return knowledge
    }

    /// Whether the dictionary has the word. One that lacks a letter of it reads only the parts between, so it
    /// calls every such word right.
    private func hasWord(_ word: String, in language: String) async -> Bool {
      guard await isKnown(word, in: language) else { return false }
      for letter in Set(word.lowercased()) where letter.isLetter {
        if await isKnown("q\(letter)q", in: language) { return false }
      }
      return true
    }

    private func isKnown(_ word: String, in language: String) async -> Bool {
      if let answer = answers[language]?[word] { return answer }
      let answer = await Self.knows(word, in: language)
      answers[language, default: [:]][word] = answer
      return answer
    }
  }
#endif
