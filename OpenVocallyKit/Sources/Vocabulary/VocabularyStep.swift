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
  /// How long the Vocabulary page and a fix wait for them. No paste depends on it.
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
    _ = await dictionary.ordinary(
      among: [WordQuestion("start")], in: "Start before the first dictation", patience: Self.patience)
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
      if await written(form, with: index) != written(form, with: always) { ordinary.append(form) }
    }
    return ordinary
  }

  /// The spellings of each entry that the whole vocabulary turns into its term. It leaves an ordinary
  /// word alone, and of two terms with one spelling only one gets it.
  @concurrent nonisolated func fixes(of vocabulary: Vocabulary) async -> [[String]] {
    let index = VocabularyIndex(vocabulary)
    var fixes: [[String]] = []
    for entry in vocabulary.entries where !Task.isCancelled {
      var fixed: [String] = []
      for spelling in entry.soundsLike {
        if Self.isTerm(entry.term, await written(spelling, with: index), for: spelling) {
          fixed.append(spelling)
        }
      }
      fixes.append(fixed)
    }
    return fixes
  }

  enum Effect: Equatable {
    case written
    /// Only `always` on the entry changes the text.
    case ordinary
    case none
  }

  /// What a dictation of `heard` would do, if `vocabulary` were in use, for the entry at `position`.
  @concurrent nonisolated func effect(on heard: String, of vocabulary: Vocabulary, at position: Int) async
    -> Effect
  {
    var entries = vocabulary.entries
    let usual = await written(heard, with: VocabularyIndex(vocabulary))
    entries[position].always = true
    let always = await written(heard, with: VocabularyIndex(Vocabulary(entries: entries)))
    if usual != always { return .ordinary }
    return Self.isTerm(entries[position].term, usual, for: heard) ? .written : .none
  }

  /// A sentence start may capitalize a term such as `webhook`.
  private static func isTerm(_ term: String, _ written: String, for heard: String) -> Bool {
    written == term || written != heard && written.lowercased() == term.lowercased()
  }

  /// For the app's windows, which can wait longer than a paste.
  private nonisolated func written(_ heard: String, with index: VocabularyIndex) async -> String {
    await Self.correct(heard, with: index, asking: dictionary, patience: Self.pagePatience)
  }

  /// Off this actor, which must stay free to end the wait.
  @concurrent private static func correct(
    _ text: String, with index: VocabularyIndex, asking dictionary: any WordDictionary, patience: Duration
  ) async -> String {
    let correction = index.correction(of: text)
    let ordinary = await dictionary.ordinary(
      among: correction.questions, in: text, patience: patience)
    return correction.text(ordinary: ordinary)
  }

  public nonisolated var processor: TextProcessor {
    TextProcessor { [self] transcript in
      Transcript(await corrected(transcript.text)) ?? transcript
    }
  }
}
