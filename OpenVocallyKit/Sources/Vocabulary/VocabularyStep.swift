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
  /// How long a fix waits for them. No paste depends on it.
  private static let fixPatience = Duration.seconds(2)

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

  /// What `heard` is to a dictation of its transcript.
  struct Effect {
    /// The term alone already writes `heard`: "Github" as GitHub, or "wersela" as Vercela. As a taught
    /// spelling "wersela" would lose its ending.
    let isWritten: Bool
    /// Each of the words is an ordinary one, and teaching them changes them, here and in sentences that
    /// mean the word.
    let changesOrdinary: Bool
  }

  /// Judges the words at `range` of `transcript` for the entry at `position`.
  @concurrent nonisolated func effect(
    of range: Range<String.Index>, in transcript: String, on vocabulary: Vocabulary, at position: Int
  ) async -> Effect {
    let heard = String(transcript[range])
    var entries = vocabulary.entries
    entries[position] = entries[position].removing(heard)
    let entry = entries[position]
    let written = await written(range, in: transcript, with: Vocabulary(entries: entries))
    if written != heard,
      VocabularyIndex.isSame(heard, as: entry.term) || !VocabularyIndex.isSame(written, as: entry.term),
      await written == self.written(range, in: transcript, with: Vocabulary(entries: [entry]))
    {
      return Effect(isWritten: true, changesOrdinary: false)
    }
    entries[position].soundsLike.append(heard)
    let changes = await written != self.written(range, in: transcript, with: Vocabulary(entries: entries))
    guard changes else { return Effect(isWritten: false, changesOrdinary: false) }
    let isOrdinary = await dictionary.knowsEveryWord(of: heard, in: transcript, patience: Self.fixPatience)
    return Effect(isWritten: false, changesOrdinary: isOrdinary)
  }

  /// What a correction with `vocabulary` has for `range` of `text`.
  private nonisolated func written(
    _ range: Range<String.Index>, in text: String, with vocabulary: Vocabulary
  ) async -> String {
    await Self.correct(
      range, in: text, with: VocabularyIndex(vocabulary), asking: dictionary, patience: Self.fixPatience)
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
