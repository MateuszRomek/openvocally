import DictationCore
import Foundation
import VocabularyCore
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary")

/// The text step that writes the user's terms their way. Runs off the main actor.
public actor VocabularyStep {
  /// A text that takes longer is pasted as it was heard, so the vocabulary never holds up a paste.
  private let limit: Duration
  /// How long a dictation waits for the spelling dictionaries.
  private static let patience = Duration.milliseconds(60)
  /// How long the Vocabulary page waits for them. No paste depends on it.
  private static let pagePatience = Duration.seconds(2)

  private let dictionary: any WordDictionary
  private var index = VocabularyIndex(Vocabulary())

  public init() {
    self.init(dictionary: SystemDictionary())
  }

  init(dictionary: any WordDictionary, limit: Duration = .milliseconds(150)) {
    self.dictionary = dictionary
    self.limit = limit
  }

  public func use(_ vocabulary: Vocabulary) async {
    index = VocabularyIndex(vocabulary)
    // The first lookup starts macOS's spelling service and language guess, so it goes before a dictation.
    _ = await dictionary.ordinaryWords(
      among: ["start"], in: "Start before the first dictation", patience: Self.patience)
  }

  public func corrected(_ text: String) async -> String {
    guard !index.isEmpty else { return text }
    let corrected = await withDeadline(limit) { [index, dictionary] in
      await Self.correct(text, with: index, asking: dictionary, patience: Self.patience)
    }
    if let corrected { return corrected }
    logger.notice("The vocabulary took too long for a text of \(text.utf8.count) bytes")
    return text
  }

  /// The spellings and the term of `entry` that are ordinary words, so only `always` replaces them.
  func ordinaryForms(of entry: Vocabulary.Entry) async -> [String] {
    var entry = entry
    entry.always = false
    let index = VocabularyIndex(Vocabulary(entries: [entry]))
    entry.always = true
    let always = VocabularyIndex(Vocabulary(entries: [entry]))
    // A term is heard without its capitals, and `.env` without its dot.
    let term = entry.term.lowercased().trimmingCharacters(in: .alphanumerics.inverted)
    var ordinary: [String] = []
    for form in entry.soundsLike + [term] where !ordinary.contains(form) {
      func written(with index: VocabularyIndex) async -> String {
        await Self.correct(form, with: index, asking: dictionary, patience: Self.pagePatience)
      }
      if await written(with: index) != written(with: always) { ordinary.append(form) }
    }
    return ordinary
  }

  /// Off this actor, which must stay free to end the wait.
  @concurrent private static func correct(
    _ text: String, with index: VocabularyIndex, asking dictionary: any WordDictionary, patience: Duration
  ) async -> String {
    let correction = index.correction(of: text)
    let ordinary = await dictionary.ordinaryWords(
      among: correction.questions, in: text, patience: patience)
    return correction.text(ordinary: ordinary)
  }

  public nonisolated var processor: TextProcessor {
    TextProcessor { [self] transcript in
      Transcript(await corrected(transcript.text)) ?? transcript
    }
  }
}
