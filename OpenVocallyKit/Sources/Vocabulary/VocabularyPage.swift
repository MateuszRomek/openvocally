import Foundation
import Observation
import VocabularyCore

/// What a person is doing on the Vocabulary page: the search, the new word and the side of a row that is
/// being edited.
@MainActor @Observable public final class VocabularyPage {
  public enum Side: Hashable, Sendable {
    /// Separated by commas.
    case spellings
    case term
  }

  public struct Edit: Hashable, Sendable {
    public let word: VocabularyStore.Word.ID
    public let side: Side

    public init(word: VocabularyStore.Word.ID, side: Side) {
      self.word = word
      self.side = side
    }
  }

  /// What the page says for a moment.
  public enum Note: Equatable {
    case added(String)
    /// The word was there already.
    case exists(String)
    /// An edit left out a wrong spelling.
    case refused(VocabularyStore.Refusal)
  }

  public let store: VocabularyStore
  public var query = ""
  public var newTerm = "" {
    didSet { if !newTerm.isEmpty { clearNotes() } }
  }
  /// What became of the new word.
  public private(set) var note: Note?
  /// The new word, until the next one.
  public private(set) var lastAdded: VocabularyStore.Word.ID?
  public private(set) var edit: Edit?
  /// The text of the side that is being edited.
  public var typed = ""
  /// The wrong spelling that the last edit left out, and its word.
  public private(set) var refused: (word: VocabularyStore.Word.ID, refusal: VocabularyStore.Refusal)?

  public init(store: VocabularyStore) {
    self.store = store
  }

  /// What the page says for a moment. A note beside an open field stays with it.
  public var passingNote: Note? { note ?? (edit == nil ? refused.map { .refused($0.refusal) } : nil) }

  public func clearNotes() {
    note = nil
    refused = nil
  }

  /// Keeps what is typed and waits until it is on disk.
  public func finish() async {
    endEdit()
    await store.finish()
  }

  public func close() {
    endEdit()
    query = ""
    lastAdded = nil
    clearNotes()
  }

  public var isSearching: Bool { query.contains { !$0.isWhitespace } }

  /// The words that match the search in their term or a wrong spelling.
  public var words: [VocabularyStore.Word] {
    guard isSearching else { return store.words }
    let query = query.trimmingCharacters(in: .whitespaces)
    return store.words.filter { word in
      ([word.term] + word.soundsLike).contains { $0.localizedStandardContains(query) }
    }
  }

  // MARK: A new word

  /// Returns the word, which may exist already. The search ends, so the list shows it. Nil when nothing
  /// was added.
  @discardableResult public func add() -> VocabularyStore.Word.ID? {
    clearNotes()
    let known = store.words
    guard let id = store.teach(as: newTerm), let word = word(id) else { return nil }
    let isNew = !known.contains(word)
    note = isNew ? .added(word.term) : .exists(word.term)
    lastAdded = isNew ? id : nil
    query = ""
    newTerm = ""
    return id
  }

  // MARK: Editing in place

  /// Keeps the last edit first.
  public func begin(_ edit: Edit) {
    endEdit()
    guard let word = word(edit.word) else { return }
    refused = nil
    typed = text(of: edit.side, in: word)
    self.edit = edit
  }

  /// Return was pressed. A wrong spelling that has no effect keeps the edit open, and nothing changes.
  /// Otherwise returns the word that the row is now: another one after a rename to its term.
  public func submit() -> VocabularyStore.Word.ID? {
    guard let edit, let word = word(edit.word) else { return nil }
    if edit.side == .spellings, let refusal = refusal(among: Self.list(typed), for: word.term) {
      refused = (edit.word, refusal)
      return nil
    }
    return endEdit()
  }

  /// Keeps what is typed, without a wrong spelling that has no effect. An empty term changes nothing.
  @discardableResult public func endEdit() -> VocabularyStore.Word.ID? {
    guard let edit, let word = word(edit.word) else { return nil }
    self.edit = nil
    refused = nil
    guard typed != text(of: edit.side, in: word) else { return edit.word }
    switch edit.side {
    case .term: return store.rename(edit.word, to: typed) ?? edit.word
    case .spellings:
      let spellings = Self.list(typed)
      refused = refusal(among: spellings, for: word.term).map { (edit.word, $0) }
      store.spell(edit.word, spellings)
      return edit.word
    }
  }

  public func cancelEdit() {
    edit = nil
    refused = nil
  }

  /// Keeps what is typed in the word first. Returns the word, for `VocabularyStore.restore`: another one
  /// after a rename to its term.
  @discardableResult public func delete(_ id: VocabularyStore.Word.ID) -> VocabularyStore.Word? {
    let id = edit?.word == id ? endEdit() ?? id : id
    clearNotes()
    return store.delete(id)
  }

  /// The word after `id` in the list, or before it. Without `id`, the first one.
  public func word(after id: VocabularyStore.Word.ID?, by offset: Int = 1) -> VocabularyStore.Word.ID? {
    let words = words
    guard let index = words.firstIndex(where: { $0.id == id }) else { return words.first?.id }
    let next = index + offset
    return words.indices.contains(next) ? words[next].id : nil
  }

  private func word(_ id: VocabularyStore.Word.ID) -> VocabularyStore.Word? {
    store.words.first { $0.id == id }
  }

  private func text(of side: Side, in word: VocabularyStore.Word) -> String {
    side == .term ? word.term : word.soundsLike.joined(separator: ", ")
  }

  private func refusal(among spellings: [String], for term: String) -> VocabularyStore.Refusal? {
    spellings.lazy.compactMap { self.store.refusal(of: $0, for: term) }.first
  }

  private static func list(_ typed: String) -> [String] {
    typed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }
}
