import Foundation
import Observation
import VocabularyCore

/// Misheard words that a person selected in a transcript, on their way to the vocabulary.
@MainActor @Observable public final class VocabularyFix {
  public let heard: String
  /// Where the whole words stand in the transcript. The selection may be a part of them.
  public let range: NSRange
  public var right = ""
  /// Counts only while `ordinaryFor` is set.
  public var always = false
  private var lesson: VocabularyStore.Lesson?
  private let store: VocabularyStore

  /// Nil when the vocabulary can't use the selection, or can't change.
  public init?(_ selection: NSRange, in transcript: String, for store: VocabularyStore) {
    guard store.state == .ready, let selection = Range(selection, in: transcript),
      let words = VocabularyIndex.spokenForm(in: transcript, touching: selection)
    else { return nil }
    heard = String(transcript[words])
    range = NSRange(words, in: transcript)
    self.store = store
  }

  /// The word that an ordinary `heard` becomes only with `always`.
  public var ordinaryFor: String? {
    if case .ordinary(let term) = lesson { term } else { nil }
  }

  /// The other word that `heard` belongs to already.
  public var owner: String? {
    if case .taken(let term) = lesson { term } else { nil }
  }

  public func check() async {
    let lesson = await store.lesson(heard, as: right)
    if !Task.isCancelled { self.lesson = lesson }
  }

  /// Returns the word. Nil when nothing was saved: nothing usable is typed, `heard` belongs to another
  /// word, or it turned out to be ordinary only now, so the person has not seen the choice yet.
  public func save() async -> String? {
    let wasOffered = ordinaryFor != nil
    await check()
    switch lesson {
    case .works(let term): return teach(term)
    case .ordinary(let term) where wasOffered: return teach(term, always: always)
    case .ordinary, .taken, nil: return nil
    }
  }

  private func teach(_ term: String, always: Bool = false) -> String? {
    store.teach(heard, as: term, always: always) == nil ? nil : term
  }
}
