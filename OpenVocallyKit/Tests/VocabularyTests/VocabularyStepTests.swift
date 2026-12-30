import AppKit
import DictationCore
import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

@Suite struct VocabularyStepTests {
  private let vocabulary = Vocabulary(entries: [.init(term: "Vercel", soundsLike: ["wersel"])])

  @Test func correctsATranscript() async throws {
    let step = VocabularyStep(dictionary: FakeDictionary(misheard: ["wersel"]))
    await step.use(vocabulary)
    let transcript = try #require(Transcript("Wrzuć to na wersel."))
    #expect(await step.processor.process(transcript).text == "Wrzuć to na Vercel.")
  }

  @Test(arguments: [
    (Vocabulary.Entry(term: "Cursor", soundsLike: ["kursor", "kerser"]), ["kursor", "cursor"]),
    (.init(term: "Linear"), ["linear"]), (.init(term: "Linear", always: true), ["linear"]),
    (.init(term: ".env"), ["env"]), (.init(term: "useState", soundsLike: ["use state"]), ["use state"]),
    (.init(term: "Supabase", soundsLike: ["super base"]), []), (.init(term: "webhook"), []),
    (.init(term: "Claude", soundsLike: ["klod"]), []),
  ])
  func findsTheFormsThatOnlyAlwaysReplaces(entry: Vocabulary.Entry, ordinary: [String]) async {
    let step = VocabularyStep(
      dictionary: FakeDictionary(misheard: ["kerser", "usestate", "supabase", "claude", "klod"]))
    #expect(await step.ordinaryForms(of: entry) == ordinary)
  }

  @Test func leavesTheTranscriptAloneWithoutAVocabulary() async throws {
    let step = VocabularyStep(dictionary: FakeDictionary(misheard: ["wersel"]))
    let transcript = try #require(Transcript("Wrzuć to na wersel."))
    #expect(await step.processor.process(transcript) == transcript)
  }
}

/// Answers long after a dictation should be pasted.
private struct SlowDictionary: WordDictionary {
  func ordinaryWords(
    among words: Set<String>, in text: String, patience: Duration
  ) async -> Set<String> {
    if words.contains("wersel") { try? await Task.sleep(for: .seconds(5)) }
    return []
  }
}

@Suite struct VocabularyStepLimitTests {
  private func correct(
    _ text: String, asking dictionary: any WordDictionary, terms: Int = 1
  ) async -> (String, Duration) {
    let step = VocabularyStep(dictionary: dictionary)
    await step.use(
      Vocabulary(entries: (0..<terms).map { .init(term: "Vercel\($0)", soundsLike: ["wersel"]) }))
    var corrected = ""
    let time = await ContinuousClock().measure { corrected = await step.corrected(text) }
    return (corrected, time)
  }

  @Test func returnsTheTextWhenTheDictionaryIsSlow() async {
    let (text, time) = await correct("na wersel", asking: SlowDictionary())
    #expect(text == "na wersel")
    #expect(time < .seconds(2))
  }

  @Test func returnsTheTextWhenMatchingIsSlow() async {
    let long = (0..<2000).map { "wersel\($0)" }.joined(separator: " ")
    let (text, time) = await correct(long, asking: FakeDictionary(), terms: 2000)
    #expect(text == long)
    #expect(time < .seconds(2))
  }
}

@Suite struct VocabularyFileTests {
  private let folder = temporaryFolder()

  private func write(_ json: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(json.utf8).write(to: folder.appending(path: "vocabulary.json"))
  }

  @Test func anAbsentFileIsAnEmptyVocabulary() throws {
    #expect(try VocabularyFile(folder: folder).load() == Vocabulary())
  }

  @Test func readsBackWhatItSaved() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = VocabularyFile(folder: folder)
    let vocabulary = Vocabulary(entries: [
      .init(term: "Cursor", soundsLike: ["kursor"], always: true), .init(term: "Żabka"),
    ])
    try file.save(vocabulary)
    #expect(try file.load() == vocabulary)
  }

  @Test func aTermAloneIsEnough() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(#"{"version": 1, "vocabulary": {"entries": [{"term": "BLIK"}]}}"#)
    #expect(try VocabularyFile(folder: folder).load() == Vocabulary(entries: [.init(term: "BLIK")]))
  }

  @Test(arguments: [
    "not json", "{}", #"{"version": 1}"#, #"{"version": 1, "vocabulary": {"entries": [{}]}}"#,
  ])
  func refusesADamagedFile(contents: String) throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(contents)
    #expect(throws: VocabularyFile.ReadError.damaged) { try VocabularyFile(folder: folder).load() }
  }

  @Test func refusesAFileFromALaterVersion() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(#"{"version": 2, "terms": []}"#)
    #expect(throws: VocabularyFile.ReadError.unknownVersion(2)) { try VocabularyFile(folder: folder).load() }
  }
}

/// macOS can list a language and still accept every word in it.
private let hasPolishDictionary =
  NSSpellChecker.shared.checkSpelling(
    of: "wersel", startingAt: 0, language: "pl", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
  ).location != NSNotFound

/// These ask macOS's own dictionaries.
@Suite(.enabled(if: hasPolishDictionary, "needs the Polish dictionary"))
struct SystemDictionaryTests {
  private let patience = Duration.milliseconds(60)

  @Test func knowsPolishAndEnglishWordsInOneText() async {
    let dictionary = SystemDictionary()
    let words: Set<String> = ["drzewo", "colour", "color", "wersel"]
    _ = await dictionary.ordinaryWords(among: words, in: "drzewo", patience: patience)
    // The first answers may come after the wait, so this asks again until they are kept.
    // A busy CI machine needs seconds for the first one.
    var ordinary = words
    let end = ContinuousClock.now + .seconds(60)
    while ordinary.contains("wersel"), ContinuousClock.now < end {
      try? await Task.sleep(for: .milliseconds(50))
      ordinary = await dictionary.ordinaryWords(among: words, in: "drzewo", patience: patience)
    }
    #expect(ordinary == ["drzewo", "colour", "color"])
  }

  @Test func doesNotWaitForABusyMainActor() async {
    let dictionary = SystemDictionary()
    let (started, start) = AsyncStream<Void>.makeStream()
    let busy = Task { @MainActor in
      start.finish()
      blockThread(seconds: 0.5)
    }
    for await _ in started {}
    var ordinary: Set<String> = []
    let wait = await ContinuousClock().measure {
      ordinary = await dictionary.ordinaryWords(among: ["wersel"], in: "wersel", patience: patience)
    }
    #expect(ordinary == ["wersel"])
    #expect(wait < .milliseconds(400))
    await busy.value
  }

  private func blockThread(seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

  @Test func countsEveryWordAsOrdinaryInALanguageWithoutADictionary() async {
    let text = "今日は新しい本を買いました 明日は 友達と 映画を 見ます"
    #expect(
      await SystemDictionary().ordinaryWords(among: ["wersel"], in: text, patience: patience) == ["wersel"])
  }
}
