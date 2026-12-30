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
  public var openWord: VocabularyStore.Word.ID?
  public private(set) var note: Note?

  public init(store: VocabularyStore) {
    self.store = store
  }

  public func clearNote() { note = nil }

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

  /// A word that exists opens instead.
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

  private static func isSearch(_ query: String) -> Bool { query.contains { !$0.isWhitespace } }
}
