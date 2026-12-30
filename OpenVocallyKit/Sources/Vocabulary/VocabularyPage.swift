import Foundation
import Observation
import VocabularyCore

/// What a person is doing on the Vocabulary page: the search, the open word and the words picked in
/// the last dictation.
@MainActor @Observable public final class VocabularyPage {
  public enum Note: Equatable {
    case added(String)
    /// The word was there already, so it opened.
    case exists(String)
  }

  /// A word about to be taught.
  public struct Lesson: Sendable, Equatable {
    /// The picked words as they were heard.
    public let heard: String
    let place: Range<Int>
    let dictation: String
    let entry: Vocabulary.Entry
  }

  /// What teaching a word did.
  public struct Taught: Equatable {
    public let term: String
    public let heard: String
    /// Nil until the engine has answered.
    public fileprivate(set) var effect: TeachingEffect?
    fileprivate let dictation: String
  }

  private struct Pick: Equatable {
    let words: ClosedRange<Int>
    /// Kept while its words are picked, so a dictation into the field does not take them away.
    let dictation: LastDictation
  }

  public let store: VocabularyStore
  public var query = ""
  public var newWord = ""
  public var openWord: VocabularyStore.Word.ID?
  public private(set) var note: Note?
  /// What the picked words should be.
  public var right = ""
  public var always = false
  /// What teaching would do, once `right` is typed and the engine has answered.
  public private(set) var effect: TeachingEffect?

  private var picked: Pick?
  private var lastTaught: Taught?

  public init(store: VocabularyStore) {
    self.store = store
  }

  public func clearNote() { note = nil }

  /// Leaving the page.
  public func close() {
    query = ""
    note = nil
    openWord = nil
    clearPick()
    lastTaught = nil
  }

  // MARK: Words

  public var isSearching: Bool { Self.isSearch(query) }

  /// The words that match the search in their term or a spelling.
  public var words: [VocabularyStore.Word] {
    guard isSearching else { return store.words }
    let query = query.trimmingCharacters(in: .whitespaces)
    return store.words.filter { word in
      ([word.term] + word.soundsLike).contains { $0.localizedStandardContains(query) }
    }
  }

  /// Adds the typed word. A word that exists opens instead.
  public func add() {
    let typed = newWord
    switch store.add(typed) {
    case .done(let id):
      note = store.words.first { $0.id == id }.map { .added($0.term) }
      newWord = ""
    case .taken(let id):
      note = store.words.first { $0.id == id }.map { .exists($0.term) }
      openWord = id
      newWord = ""
    case nil: note = nil
    }
  }

  @discardableResult public func delete(_ id: VocabularyStore.Word.ID) -> VocabularyStore.Word? {
    if openWord == id { openWord = nil }
    note = nil
    return store.delete(id)
  }

  /// The word after `id` in the list, or before it. Without `id`, the first one.
  public func word(after id: VocabularyStore.Word.ID?, by offset: Int = 1) -> VocabularyStore.Word.ID? {
    let words = words
    guard let index = words.firstIndex(where: { $0.id == id }) else { return words.first?.id }
    let next = index + offset
    return words.indices.contains(next) ? words[next].id : nil
  }

  // MARK: The last dictation

  public var dictation: LastDictation? { picked?.dictation ?? store.lastDictation }

  public var pick: ClosedRange<Int>? { picked?.words }

  /// Picks words of the last dictation, or none.
  public func pick(_ words: ClosedRange<Int>?) {
    guard words != pick else { return }
    guard let words, let dictation, words.upperBound < dictation.text.words.count else {
      clearPick()
      return
    }
    picked = Pick(words: words, dictation: dictation)
    always = false
    effect = nil
    lastTaught = nil
  }

  public func clearPick() {
    picked = nil
    right = ""
    always = false
    effect = nil
  }

  /// What was heard in the picked words.
  public var heard: String? { picked.map { $0.dictation.text.heard(in: $0.words) } }

  /// The user's term when the one picked word is a place that the vocabulary changed.
  public var changedTerm: String? {
    guard let picked, picked.words.count == 1 else { return nil }
    return picked.dictation.text.words[picked.words.lowerBound].term
  }

  /// Opens the word that changed the picked place.
  public func openChangedWord() {
    openWord = changedTerm.flatMap(store.word(named:))?.id
    clearPick()
  }

  /// What `teach()` would teach. Nil until the right form is typed.
  public var lesson: Lesson? {
    guard let picked, changedTerm == nil, let heard, let term = VocabularyStore.term(right), term != heard
    else { return nil }
    let text = picked.dictation.text
    return Lesson(
      heard: heard, place: text.heardPlace(of: picked.words), dictation: text.heard,
      entry: store.entry(teaching: heard, as: term))
  }

  /// Asks the engine what the lesson does, for the ordinary-word warning. Run it when `lesson` changes.
  public func foresee() async {
    guard let lesson else {
      effect = nil
      return
    }
    let effect = await effect(of: lesson)
    guard !Task.isCancelled, self.lesson == lesson else { return }
    self.effect = effect
  }

  public func teach() async {
    guard let lesson else { return }
    var entry = lesson.entry
    entry.always = entry.always || always
    let foreseen = always ? nil : effect
    store.teach(entry)
    lastTaught = Taught(term: entry.term, heard: lesson.heard, effect: foreseen, dictation: lesson.dictation)
    clearPick()
    guard foreseen == nil else { return }
    let effect = await store.effect(of: entry, at: lesson.place, in: lesson.dictation)
    if lastTaught?.heard == lesson.heard { lastTaught?.effect = effect }
  }

  /// The word taught last, while its dictation is still the last one.
  public var taught: Taught? {
    guard let lastTaught, store.lastDictation?.text.heard == lastTaught.dictation else { return nil }
    return lastTaught
  }

  private func effect(of lesson: Lesson) async -> TeachingEffect {
    await store.effect(of: lesson.entry, at: lesson.place, in: lesson.dictation)
  }

  private static func isSearch(_ query: String) -> Bool { query.contains { !$0.isWhitespace } }
}
