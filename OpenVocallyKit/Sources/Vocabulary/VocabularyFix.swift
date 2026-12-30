import Foundation
import Observation
import VocabularyCore

/// Misheard words that a person selected in a transcript, on their way to the vocabulary.
@MainActor @Observable public final class VocabularyFix {
  public let heard: String
  /// Where the whole words stand in the transcript. The selection may be a part of them.
  public let range: NSRange
  /// What the words should be. Starts as `heard`.
  public var right: String
  private var lesson: VocabularyStore.Lesson?
  private let words: Range<String.Index>
  private let transcript: String
  private let store: VocabularyStore

  /// Nil when the vocabulary can't use the selection, or can't change.
  public init?(_ selection: NSRange, in transcript: String, for store: VocabularyStore) {
    guard store.state == .ready, let selection = Range(selection, in: transcript),
      let words = VocabularyIndex.spokenForm(in: transcript, touching: selection)
    else { return nil }
    heard = String(transcript[words])
    right = heard
    range = NSRange(words, in: transcript)
    self.words = words
    self.transcript = transcript
    self.store = store
  }

  /// There is nothing to save.
  public var isUnchanged: Bool {
    let right = right.trimmingCharacters(in: .whitespacesAndNewlines)
    return right.isEmpty || right == heard
  }

  /// The word that ordinary words turn into from now on. Nil when the words heard are not ordinary,
  /// don't become a wrong spelling, or stay as they are where they stand.
  public var changesOrdinaryWords: String? {
    guard let lesson, lesson.owner == nil, lesson.effect == .changesOrdinaryWords, lesson.term != heard, !isUnchanged
    else { return nil }
    return lesson.term
  }

  /// The other word that `heard` is itself.
  public var owner: String? { lesson?.owner }

  public func check() async {
    let lesson = isUnchanged ? nil : await store.lesson(words, in: transcript, as: right)
    if !Task.isCancelled { self.lesson = lesson }
  }

  /// Returns the word. Nil when nothing was saved, because nothing usable is typed or `heard` is another
  /// word.
  public func save() async -> String? {
    await check()
    guard let lesson, lesson.owner == nil else { return nil }
    store.forget(heard, exceptIn: lesson.term)
    store.teach(lesson.effect == .isWritten ? [] : [heard], as: lesson.term)
    return lesson.term
  }
}
