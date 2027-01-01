import DictationCore
import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

/// Knows every word except `misheard`, and knows that `english` is not Polish.
struct FakeDictionary: WordDictionary {
  private static let english: Set<String> = ["use", "state"]
  var misheard: Set<String> = []

  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion> {
    questions.filter {
      !misheard.contains($0.word) && !($0.language == .polish && Self.english.contains($0.word))
    }
  }
}

/// macOS's dictionaries without the hurry of a dictation, for a busy CI machine.
struct PatientDictionary: WordDictionary {
  private let dictionary = SystemDictionary()

  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion> {
    await dictionary.ordinary(among: questions, in: text, patience: .seconds(60))
  }
  #if FEATURE_LEARN_FROM_EDITS
    func otherLanguage(of text: String) async -> OtherLanguage? { await dictionary.otherLanguage(of: text) }

    func ordinary(
      among questions: Set<WordQuestion>, in language: OtherLanguage, patience: Duration
    ) async -> Set<WordQuestion> {
      await dictionary.ordinary(among: questions, in: language, patience: .seconds(60))
    }
  #endif
}

func temporaryFolder() -> URL {
  FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
}

/// A store on its own folder, as the app has at one launch. `relaunched()` is the next.
@MainActor final class Bench {
  let folder: URL
  let store: VocabularyStore
  let page: VocabularyPage
  private let misheard: Set<String>

  init(misheard: Set<String> = ["wersel", "reykast"], folder: URL = temporaryFolder()) {
    self.folder = folder
    self.misheard = misheard
    store = VocabularyStore(
      file: VocabularyFile(folder: folder),
      // A busy CI machine can need more than a dictation waits.
      step: VocabularyStep(dictionary: FakeDictionary(misheard: misheard), limit: .seconds(60)))
    page = VocabularyPage(store: store)
  }

  func relaunched() async -> Bench {
    await store.finish()
    let next = Bench(misheard: misheard, folder: folder)
    await next.store.load()
    return next
  }

  func remove() {
    try? FileManager.default.removeItem(at: folder)
  }

  var fileURL: URL { folder.appending(path: "vocabulary.json") }

  func write(_ contents: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(contents.utf8).write(to: fileURL)
  }

  func lockFile(_ isLocked: Bool) {
    try? FileManager.default.setAttributes([.immutable: isLocked], ofItemAtPath: fileURL.path)
  }

  /// What the files that were set aside hold.
  func keptFiles() throws -> [String] {
    try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.lastPathComponent != fileURL.lastPathComponent }
      .map { try String(contentsOf: $0, encoding: .utf8) }
  }

  /// What the next dictation of `text` pastes.
  func dictate(_ text: String) async throws -> String {
    await store.finish()
    return await store.processor.process(try #require(Transcript(text))).text
  }

  func id(_ term: String) throws -> VocabularyStore.Word.ID { try #require(store.word(named: term)).id }
}
