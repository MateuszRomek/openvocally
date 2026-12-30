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
    guard !index.isEmpty else { return }
    // The first lookup starts macOS's spelling service and language guess, so it goes before a dictation.
    _ = await dictionary.ordinary(
      among: [WordQuestion("start")], in: "Start before the first dictation", patience: Self.patience)
  }

  public func corrected(_ text: String) async -> String {
    guard !index.isEmpty else { return text }
    let corrected = await withDeadline(limit) { [index, dictionary] in
      await Self.correct(in: text, with: index, asking: dictionary, patience: Self.patience)
    }
    if let corrected { return corrected }
    logger.notice("The vocabulary took too long for a text of \(text.utf8.count) bytes")
    return text
  }

  /// The forms of `entry` that are ordinary words, so only `always` replaces them, and those that have it.
  func ordinaryForms(of entry: Vocabulary.Entry) async -> [String] {
    var plain = entry
    plain.always = []
    let index = VocabularyIndex(Vocabulary(entries: [plain]))
    var ordinary: [String] = []
    for form in entry.forms where !ordinary.contains(where: { VocabularyIndex.isSame($0, as: form) }) {
      let always = VocabularyIndex(Vocabulary(entries: [plain.changingAlways(form)]))
      if entry.isAlways(form) {
        ordinary.append(form)
      } else if await written(in: form, with: index) != written(in: form, with: always) {
        ordinary.append(form)
      }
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
        if Self.isTerm(entry.term, await written(in: spelling, with: index), for: spelling) {
          fixed.append(spelling)
        }
      }
      fixes.append(fixed)
    }
    return fixes
  }

  struct Effect {
    /// Set when `heard` is ordinary in its sentence: the form that must always change for `heard` to
    /// change there. With `hasEnding` it is `heard` without its ending, such as `kodeks` for "kodeksie".
    let ordinaryForm: String?
    /// The term alone writes `heard` with its ending, and as a spelling `heard` would lose it.
    let hasEnding: Bool
  }

  /// What a dictation of `transcript` would do with `range` if the entry at `position` had the words there
  /// as a spelling too.
  @concurrent nonisolated func effect(
    of range: Range<String.Index>, in transcript: String, on vocabulary: Vocabulary, at position: Int
  ) async -> Effect {
    let heard = String(transcript[range])
    func written(with vocabulary: Vocabulary) async -> String {
      await self.written(range, in: transcript, with: VocabularyIndex(vocabulary))
    }
    /// Whether `vocabulary` turns the words into the term of `entry` with an ending, such as "Vercela".
    func isInflected(_ entry: Vocabulary.Entry, in vocabulary: Vocabulary) async -> Bool {
      let result = await written(with: vocabulary)
      guard result != heard, !VocabularyIndex.isSame(result, as: entry.term) else { return false }
      return await result == written(with: Vocabulary(entries: [entry]))
    }
    func using(_ entry: Vocabulary.Entry) -> Vocabulary {
      var entries = vocabulary.entries
      entries[position] = entry
      return Vocabulary(entries: entries)
    }
    let known = vocabulary.entries[position]
    let plain = known.removing(heard)
    if await isInflected(plain, in: using(plain)) { return Effect(ordinaryForm: nil, hasEnding: true) }
    let taught = known.adding(heard)
    let usual = await written(with: using(taught))
    var ordinaryForm: String?
    // An index ignores the spelling "cursora", because it is the term with an ending.
    for form in [heard, known.word] where ordinaryForm == nil {
      if await written(with: using(taught.changingAlways(form))) != usual { ordinaryForm = form }
    }
    guard ordinaryForm != nil else { return Effect(ordinaryForm: nil, hasEnding: false) }
    for form in plain.forms {
      let entry = plain.changingAlways(form)
      if await isInflected(entry, in: using(entry)) { return Effect(ordinaryForm: form, hasEnding: true) }
    }
    return Effect(ordinaryForm: ordinaryForm, hasEnding: false)
  }

  /// A sentence start may capitalize a term such as `webhook`.
  private static func isTerm(_ term: String, _ written: String, for heard: String) -> Bool {
    written == term || written != heard && written.lowercased() == term.lowercased()
  }

  /// For the app's windows, which can wait longer than a paste.
  private nonisolated func written(
    _ range: Range<String.Index>? = nil, in text: String, with index: VocabularyIndex
  ) async -> String {
    await Self.correct(range, in: text, with: index, asking: dictionary, patience: Self.pagePatience)
  }

  /// Off this actor, which must stay free to end the wait. Returns the part for `range`, or all of `text`.
  @concurrent private static func correct(
    _ range: Range<String.Index>? = nil, in text: String, with index: VocabularyIndex,
    asking dictionary: any WordDictionary, patience: Duration
  ) async -> String {
    let correction = index.correction(of: text)
    let ordinary = await dictionary.ordinary(
      among: correction.questions, in: text, patience: patience)
    return correction.text(of: range ?? text.startIndex..<text.endIndex, ordinary: ordinary)
  }

  public nonisolated var processor: TextProcessor {
    TextProcessor { [self] transcript in
      Transcript(await corrected(transcript.text)) ?? transcript
    }
  }
}
