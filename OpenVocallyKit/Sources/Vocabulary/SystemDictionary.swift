import AppKit
import DictationCore
import NaturalLanguage
import VocabularyCore
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary")

/// The macOS spelling dictionaries. Apple does not say that `NSSpellChecker` is safe off the main
/// thread, and the app's text fields share its one instance, so each word is looked up on the main
/// actor. This actor keeps the answers, asks only for new words and waits at most `patience`.
actor SystemDictionary: WordDictionary {
  private static let patience = Duration.milliseconds(60)
  /// A dictation mixes Polish and English.
  private static let usual = ["pl", "en", "en_GB"]
  /// In a shorter text the guess of a third language is chance.
  private static let fewestWordsToGuess = 4
  /// Spanish is often taken for Catalan first, so a second guess counts too.
  private static let leastConfidence = 0.1

  /// By language, then by word.
  private var answers: [String: [String: Bool]] = [:]
  private var installed: Set<String>?

  func ordinaryWords(among words: Set<String>, in text: String) async -> Set<String> {
    guard !words.isEmpty else { return [] }
    let guesses = Self.otherLanguages(of: text)
    let answer = await withDeadline(Self.patience) { await self.lookUp(words, guesses: guesses) }
    if let answer { return answer }
    logger.notice("The spelling dictionary did not answer in time")
    return words.filter { isOrdinary($0, in: Self.usual + guesses) ?? true }
  }

  /// One main actor job per lookup, so a long list never holds up a frame.
  private func lookUp(_ words: Set<String>, guesses: [String]) async -> Set<String> {
    let installed =
      if let known = self.installed { known } else { await Self.installedLanguages() }
    self.installed = installed
    let others = guesses.filter(installed.contains)
    // Without a dictionary nothing tells the language's words from misheard terms.
    if others.isEmpty, !guesses.isEmpty { return words }
    let languages = Self.usual + others
    for word in words {
      for language in languages where isOrdinary(word, in: languages) == nil {
        guard !Task.isCancelled else { return words }
        answers[language, default: [:]][word] = await Self.knows(word, in: language)
      }
    }
    return words.filter { isOrdinary($0, in: languages) ?? true }
  }

  /// Nil when a dictionary that could know the word has not been asked.
  private func isOrdinary(_ word: String, in languages: [String]) -> Bool? {
    let known = languages.map { answers[$0]?[word] }
    return known.contains(true) ? true : known.contains(nil) ? nil : false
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
