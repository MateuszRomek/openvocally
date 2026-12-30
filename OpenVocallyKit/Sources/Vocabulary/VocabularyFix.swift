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
  /// Counts only while `isOrdinary`. On at first, because the person has just asked for the change.
  public var always = true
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

  /// `heard` is ordinary words in its sentence, so only `always` changes them there.
  public var isOrdinary: Bool { lesson.map { $0.owner == nil && $0.effect.ordinaryForm != nil } ?? false }

  /// The other word that `heard` is itself.
  public var owner: String? { lesson?.owner }

  public func check() async {
    let lesson = isUnchanged ? nil : await store.lesson(words, in: transcript, as: right)
    if !Task.isCancelled { self.lesson = lesson }
  }

  /// Returns the word. Nil when nothing was saved: nothing usable is typed, `heard` is another word, or it
  /// turned out to be ordinary only now, so the person has not seen the choice yet.
  public func save() async -> String? {
    let wasOffered = isOrdinary
    await check()
    guard let lesson, lesson.owner == nil, !isOrdinary || wasOffered else { return nil }
    store.forget(heard, exceptIn: lesson.term)
    guard !isOrdinary || always else {
      store.add(lesson.term)
      return lesson.term
    }
    if lesson.effect.hasEnding { store.forget(heard) }
    store.teach(
      lesson.effect.hasEnding ? nil : heard, as: lesson.term, always: lesson.effect.ordinaryForm)
    return lesson.term
  }
}
