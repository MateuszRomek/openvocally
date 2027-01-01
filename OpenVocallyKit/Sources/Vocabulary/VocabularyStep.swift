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
  enum Effect {
    /// The term alone already writes `heard`: "Github" as GitHub, or "wersela" as Vercela. As a wrong
    /// spelling "wersela" would lose its ending.
    case isWritten
    /// Each of the words is an ordinary one, and as a wrong spelling they change, here and in sentences
    /// that mean the word.
    case changesOrdinaryWords
    case changesNoOrdinaryWord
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
      return .isWritten
    }
    entries[position].wrongSpellings.append(heard)
    let changes = await written != self.written(range, in: transcript, with: Vocabulary(entries: entries))
    guard changes else { return .changesNoOrdinaryWord }
    let isOrdinary = await dictionary.knowsEveryWord(of: heard, in: transcript, patience: Self.fixPatience)
    return isOrdinary ? .changesOrdinaryWords : .changesNoOrdinaryWord
  }

  /// What to list as a wrong spelling of the entry at `position`, so that a dictation writes the words at
  /// `range` of `text` as the person did. Nil when the term alone does that, and when no spelling does.
  @concurrent nonisolated func spelling(
    for range: Range<String.Index>, in text: String, writtenAs written: String, on vocabulary: Vocabulary,
    at position: Int
  ) async -> String? {
    let heard = String(text[range])
    var entries = vocabulary.entries
    let entry = entries[position].removing(heard)
    func writes(_ spellings: [String]) async -> Bool {
      entries[position] = entry
      entries[position].wrongSpellings += spellings
      let result = await self.written(range, in: text, with: Vocabulary(entries: entries))
      return result != heard && Self.isWritten(result, as: written)
    }
    if await writes([]) { return nil }
    for spelling in VocabularyIndex.wrongSpellings(heard: heard, writtenAs: written, for: entry.term) {
      let isTaken = vocabulary.entries.contains {
        $0.term != entry.term
          && (VocabularyIndex.isSame($0.term, as: spelling) || $0 != $0.removing(spelling))
      }
      guard !isTaken, !VocabularyIndex.isOtherForm(spelling, of: entry.term), await writes([spelling]) else {
        continue
      }
      // "git hub" is GitHub, whatever its words are.
      if spelling == heard || VocabularyIndex.isSame(spelling, as: entry.term) { return spelling }
      if await !dictionary.knowsEveryWord(of: spelling, in: text, patience: Self.fixPatience) {
        return spelling
      }
    }
    return nil
  }

  /// Many apps type a curly apostrophe, and the corrector writes a straight one.
  private static func isWritten(_ result: String, as written: String) -> Bool {
    result == written.replacing("\u{2019}", with: "'")
  }

  #if FEATURE_LEARN_FROM_EDITS
    /// The words that an edit teaches, without those that change nothing in `vocabulary`.
    /// `paste` is where the pasted text stands in `field`, as the field was right after the paste.
    @concurrent nonisolated func learnedWords(
      field: String, paste: Range<String.Index>, edited: String, knowing vocabulary: Vocabulary
    ) async -> [LearnedWord] {
      let words = await EditedPaste(field: field, paste: paste, edited: edited)
        .learnedWords(knowing: vocabulary, asking: dictionary, patience: Self.fixPatience)
      var new: [LearnedWord] = []
      for word in words where await isUseful(word, in: field, to: vocabulary) { new.append(word) }
      return new
    }

    /// Whether saving the word makes the next dictation write it, or at least adds a name that the corrector
    /// can find by its sound.
    private nonisolated func isUseful(
      _ word: LearnedWord, in field: String, to vocabulary: Vocabulary
    ) async -> Bool {
      var entries = vocabulary.entries
      let position = entries.firstIndex { $0.term == word.term } ?? entries.endIndex
      if position == entries.endIndex {
        if word.isBaseCertain { return true }
        entries.append(Vocabulary.Entry(term: word.term, mayHaveEnding: true))
      } else {
        let isListed = entries[position] != entries[position].removing(String(field[word.range]))
        if isListed { return false }
        if Self.isWritten(await written(word.range, in: field, with: vocabulary), as: word.written) {
          return false
        }
        if word.isBaseCertain { entries[position].mayHaveEnding = false }
      }
      let spelling = await spelling(
        for: word.range, in: field, writtenAs: word.written, on: Vocabulary(entries: entries), at: position)
      if let spelling { entries[position].wrongSpellings.append(spelling) }
      let result = await written(word.range, in: field, with: Vocabulary(entries: entries))
      return Self.isWritten(result, as: word.written)
    }
  #endif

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
