import Foundation
import Observation
import VocabularyCore

/// What a person is doing on the Vocabulary page: the search and the open word.
@MainActor @Observable public final class VocabularyPage {
  public enum Note: Equatable {
    case added(String)
    /// The word was there already, so it opened.
    case exists(String)
  }

  public let store: VocabularyStore
  public var query = ""
  public var newWord = ""
  /// Closing a word keeps the term typed in it.
  public var openWord: VocabularyStore.Word.ID? {
    willSet { keepTypedTerm() }
    didSet { showTerm() }
  }
  /// The term of the open word as it is being typed.
  public var typedTerm = ""
  public private(set) var note: Note?
  private var fixes: [VocabularyStore.Word.ID: [String]] = [:]

  public init(store: VocabularyStore) {
    self.store = store
  }

  public func clearNote() { note = nil }

  /// Keeps what is typed and waits until it is on disk.
  public func finish() async {
    keepTypedTerm()
    await store.finish()
  }

  public func close() {
    query = ""
    note = nil
    openWord = nil
  }

  public var isSearching: Bool { Self.isSearch(query) }

  /// The words that match the search in their term or a spelling.
  public var words: [VocabularyStore.Word] {
    guard isSearching else { return store.words }
    let query = query.trimmingCharacters(in: .whitespaces)
    return store.words.filter { word in
      ([word.term] + word.soundsLike).contains { $0.localizedStandardContains(query) }
    }
  }

  /// The spellings that a dictation really turns into the word, once `checkFixes` has found out.
  public func fixes(of word: VocabularyStore.Word) -> [String] {
    word.soundsLike.filter { fixes[word.id]?.contains($0) == true }
  }

  /// Call it again after the words change.
  public func checkFixes() async {
    let fixes = await store.fixes()
    if !Task.isCancelled { self.fixes = fixes }
  }

  /// Returns the new word. One that exists opens instead. Either way the search ends, so the list shows the word.
  @discardableResult public func add() -> VocabularyStore.Word.ID? {
    let naming = store.add(newWord)
    if naming != nil { query = "" }
    switch naming {
    case .done(let id):
      note = store.words.first { $0.id == id }.map { .added($0.term) }
      newWord = ""
      return id
    case .taken(let id):
      note = store.words.first { $0.id == id }.map { .exists($0.term) }
      openWord = id
      newWord = ""
    case nil: note = nil
    }
    return nil
  }

  /// Gives the open word its typed term. A word that has that term opens instead.
  public func rename() {
    guard let openWord else { return }
    if case .taken(let id) = store.rename(openWord, to: typedTerm) {
      note = store.words.first { $0.id == id }.map { .exists($0.term) }
      showTerm()
      query = ""
      self.openWord = id
    } else {
      showTerm()
    }
  }

  /// Puts back the open word's term.
  public func showTerm() {
    typedTerm = store.words.first { $0.id == openWord }?.term ?? ""
  }

  private func keepTypedTerm() {
    if let openWord { store.rename(openWord, to: typedTerm) }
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

  private static func isSearch(_ query: String) -> Bool { query.contains { !$0.isWhitespace } }
}
