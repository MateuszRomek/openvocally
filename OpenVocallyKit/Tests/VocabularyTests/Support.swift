import DictationCore
import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

/// Knows every word except `misheard`.
struct FakeDictionary: WordDictionary {
  var misheard: Set<String> = []

  func ordinaryWords(
    among words: Set<String>, in text: String, patience: Duration
  ) async -> Set<String> {
    words.subtracting(misheard)
  }
}

func temporaryFolder() -> URL {
  FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
}

/// A store on its own folder and preferences, as the app has at one launch. `relaunched()` is the next.
@MainActor final class Bench {
  let folder: URL
  let store: VocabularyStore
  let page: VocabularyPage
  private let suite: String
  private let misheard: Set<String>

  init(misheard: Set<String> = ["wersel", "reykast"], folder: URL = temporaryFolder(), suite: String? = nil)
    throws
  {
    self.folder = folder
    self.suite = suite ?? "vocabulary-tests-\(UUID().uuidString)"
    self.misheard = misheard
    store = VocabularyStore(
      file: VocabularyFile(folder: folder), defaults: try #require(UserDefaults(suiteName: self.suite)),
      // A busy CI machine can need more than a dictation waits.
      step: VocabularyStep(dictionary: FakeDictionary(misheard: misheard), limit: .seconds(60)))
    page = VocabularyPage(store: store)
  }

  /// Waits until the last change is on disk and the last dictation shows how it reads now.
  func settle() async {
    await store.finish()
    await store.reading?.value
  }

  func relaunched() async throws -> Bench {
    await store.finish()
    let next = try Bench(misheard: misheard, folder: folder, suite: suite)
    await next.store.load()
    return next
  }

  func remove() {
    UserDefaults.standard.removePersistentDomain(forName: suite)
    try? FileManager.default.removeItem(at: folder)
  }

  var fileURL: URL { folder.appending(path: "vocabulary.json") }

  func write(_ contents: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(contents.utf8).write(to: fileURL)
  }

  /// What the next dictation of `text` pastes. History then has it.
  @discardableResult func dictate(_ text: String) async throws -> String {
    await store.finish()
    let pasted = await store.processor.process(try #require(Transcript(text))).text
    store.historyShows(pasted)
    // The store hears of the dictation from a stream.
    let end = ContinuousClock.now + .seconds(60)
    while store.lastDictation?.pasted.heard != text, ContinuousClock.now < end {
      try await Task.sleep(for: .milliseconds(5))
    }
    return pasted
  }

  func id(_ term: String) throws -> VocabularyStore.Word.ID { try #require(store.word(named: term)).id }

  /// Picks the words from `first` to `last` in the last dictation.
  func pick(_ first: String, _ last: String? = nil) throws {
    let text = try #require(page.dictation).text
    func index(_ word: String) throws -> Int {
      try #require(
        text.words.firstIndex {
          String(decoding: Array(text.text.utf16)[$0.range], as: UTF16.self) == word
        })
    }
    page.pick(try index(first)...index(last ?? first))
  }
}
