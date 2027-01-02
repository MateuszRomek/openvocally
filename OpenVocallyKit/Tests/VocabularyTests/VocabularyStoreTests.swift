import Foundation
import Observation
import Testing
import VocabularyCore

@testable import Vocabulary

@MainActor @Suite struct VocabularyStoreTests {
  @Test func isEmptyAtFirstAndWritesNoFile() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.words.isEmpty)
    #expect(try await bench.dictate("Wrzuć to na wersel.") == "Wrzuć to na wersel.")
    #expect(!FileManager.default.fileExists(atPath: bench.fileURL.path))
  }

  @Test func anAddedWordCorrectsTheNextDictationAndSurvivesARelaunch() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("  Vercel ", wrongSpellings: ["wersel"])
    #expect(try await bench.dictate("Wrzuć to na wersel.") == "Wrzuć to na Vercel.")

    let next = await bench.relaunched()
    #expect(next.store.words.map(\.entry) == [.init(term: "Vercel", wrongSpellings: ["wersel"])])
    #expect(try await next.dictate("Wrzuć to na wersel.") == "Wrzuć to na Vercel.")
  }

  @Test func eachEditChangesTheNextDictation() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let id = try #require(bench.store.add("Vercel", wrongSpellings: ["kursor"]))
    #expect(try await bench.dictate("otwórz kursor") == "otwórz Vercel")
    bench.store.rename(id, to: "Cursor")
    #expect(try await bench.dictate("otwórz kursor, cursor") == "otwórz Cursor, cursor")
    bench.store.setWrongSpellings(["cursor"], of: id)
    #expect(try await bench.dictate("otwórz kursor, cursor") == "otwórz kursor, Cursor")
    bench.store.setWrongSpellings([], of: id)
    #expect(try await bench.dictate("otwórz kursor, cursor") == "otwórz kursor, cursor")
    let deleted = try #require(bench.store.delete(id))
    #expect(await bench.relaunched().store.words.isEmpty)
    bench.store.restore(deleted)
    #expect(await bench.relaunched().store.words.map(\.term) == ["Cursor"])
  }

  @Test func addsANewWordFromWhatWasHeard() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.add(" useState ", wrongSpellings: ["use state"]) == (try bench.id("useState")))
    #expect(bench.store.words.map(\.entry) == [.init(term: "useState", wrongSpellings: ["use state"])])
    #expect(try await bench.dictate("Tutaj jest use state do poprawy.") == "Tutaj jest useState do poprawy.")
  }

  @Test func givesTheWordThatHasTheTermOneMoreSpelling() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("Vercel", wrongSpellings: ["versal"])
    bench.store.add("vercel", wrongSpellings: ["reykast"])
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", wrongSpellings: ["versal", "reykast"])])
  }

  @Test func addsOnlyTheWordWhenWhatWasHeardIsTooShort() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("AI", wrongSpellings: ["ej"])
    #expect(bench.store.words.map(\.entry) == [.init(term: "AI")])
    #expect(bench.store.add("!", wrongSpellings: ["ej aj"]) == nil)
  }

  @Test func manyQuickChangesEndWithTheLastOneOnDisk() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    for number in 0..<50 { bench.store.add("Term\(number)") }
    bench.store.delete(try bench.id("Term7"))
    #expect(await bench.relaunched().store.words.count == 49)
  }

  @Test func aTermInAnotherCaseIsTheSameWord() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let github = try #require(bench.store.add("GitHub", wrongSpellings: ["githab"]))
    #expect(bench.store.add("github") == github)
    #expect(bench.store.rename(github, to: "Github") == github)
    #expect(bench.store.words.map(\.entry) == [.init(term: "Github", wrongSpellings: ["githab"])])
  }

  @Test func aRenameToAWordThatExistsMergesThem() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let cursor = try #require(bench.store.add("Cursor", wrongSpellings: ["kursor"]))
    let typo = try #require(bench.store.add("Cursro", wrongSpellings: ["kerser"]))
    // Saved as two words first, so that only the merge can change the file.
    await bench.store.finish()
    #expect(bench.store.rename(typo, to: "cursor") == cursor)
    let merged = [Vocabulary.Entry(term: "Cursor", wrongSpellings: ["kursor", "kerser"])]
    #expect(bench.store.words.map(\.entry) == merged)
    #expect(try await bench.dictate("otwórz kerser") == "otwórz Cursor")
    #expect(await bench.relaunched().store.words.map(\.entry) == merged)
  }

  /// Whether a word still has `mayHaveEnding` after `change` and a relaunch.
  private func keepsMark(
    _ change: (VocabularyStore, VocabularyStore.Word) async -> Void
  ) async throws -> Bool {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("Zustanda", mayHaveEnding: true)
    await change(bench.store, try #require(bench.store.words.first))
    return try #require(await bench.relaunched().store.words.first).entry.mayHaveEnding
  }

  @Test func aWordKeepsItsMarkWhenNobodySaysWhatItIs() async throws {
    #expect(try await keepsMark { _, _ in })
    #expect(
      try await keepsMark { store, word in if let word = store.delete(word.id) { store.restore(word) } })
    #expect(try await keepsMark { store, _ in await Self.teach(store, isBaseCertain: false) })
  }

  @Test func aPersonWhoChangesOrTypesAWordTakesItsMark() async throws {
    #expect(try await !keepsMark { store, _ in await Self.teach(store, isBaseCertain: true) })
    #expect(try await !keepsMark { store, word in _ = store.rename(word.id, to: "zustanda") })
    #expect(try await !keepsMark { store, word in store.setWrongSpellings(["zustanta"], of: word.id) })
    #expect(try await !keepsMark { store, _ in _ = store.add("Zustanda") })
  }

  private static func teach(_ store: VocabularyStore, isBaseCertain: Bool) async {
    let text = "Mamy zustante od dawna."
    guard let range = text.range(of: "zustante") else { return }
    await store.learn(range, in: text, as: "Zustanda", written: "Zustanda", isBaseCertain: isBaseCertain)
  }

  @Test func neverMarksAWordThatExists() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("Zustanda")
    await Self.teach(bench.store, isBaseCertain: false)
    #expect(bench.store.words.map(\.entry.mayHaveEnding) == [false])
  }

  @Test(arguments: [#""yes""#, "1", "0", "[]", "{}", "null"])
  func anOddMarkCountsAsNoMark(mark: String) async throws {
    let bench = Bench()
    defer { bench.remove() }
    try bench.write(
      #"{"version": 1, "vocabulary": {"entries": [{"term": "Zustanda", "soundsLike": ["zustanta"], "#
        + #""mayHaveEnding": \#(mark)}, {"term": "Vercel", "soundsLike": []}]}}"#)
    await bench.store.load()
    #expect(
      bench.store.words.map(\.entry) == [
        .init(term: "Vercel"), .init(term: "Zustanda", wrongSpellings: ["zustanta"]),
      ])
  }

  @Test func aSpellingBelongsToTheLatestWord() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let versal = try #require(bench.store.add("Versal", wrongSpellings: ["wersel", "wersal"]))
    let vercel = try #require(bench.store.add("Vercel"))
    bench.store.setWrongSpellings(["Wersel"], of: vercel)
    #expect(bench.store.words.map(\.wrongSpellings) == [["Wersel"], ["wersal"]])
    let deleted = try #require(bench.store.delete(versal))
    bench.store.add("Wersal")
    bench.store.restore(deleted)
    #expect(bench.store.words.map(\.wrongSpellings) == [["Wersel"], [], []])
    bench.store.rename(vercel, to: "Wersel")
    #expect(bench.store.words.map(\.wrongSpellings) == [[], [], []])
  }

  @Test func leavesOutWhatHasNoEffect() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.add(" ") == nil)
    #expect(bench.store.add("++") == nil)
    bench.store.add("Figma")
    let id = try #require(bench.store.add("AI"))
    bench.store.setWrongSpellings(
      ["ej", "ej  aj", "Ej aj", "AI", "figma", "one two three four five"], of: id)
    #expect(bench.store.word(named: "AI")?.wrongSpellings == ["ej aj"])
    #expect(bench.store.refusal(of: "ej", for: "AI") == .tooShort("ej"))
    #expect(
      bench.store.refusal(of: "one two three four five", for: "AI") == .tooLong("one two three four five"))
    #expect(bench.store.refusal(of: "figma", for: "AI") == .isWord("Figma"))
    #expect(bench.store.refusal(of: "figma", for: "Figma") == nil)
  }

  @Test(arguments: [
    ("not json", VocabularyFile.ReadError.damaged),
    (#"{"version": 2, "terms": ["Vercel"]}"#, .unknownVersion(2)),
  ])
  func neverOverwritesAFileItCannotRead(contents: String, reason: VocabularyFile.ReadError) async throws {
    let bench = Bench()
    defer { bench.remove() }
    try bench.write(contents)
    await bench.store.load()
    #expect(bench.store.state == .unreadable(reason))
    #expect(bench.store.add("Vercel") == nil)
    bench.store.save()
    await bench.store.finish()
    #expect(try String(contentsOf: bench.fileURL, encoding: .utf8) == contents)

    await bench.store.startOver()
    bench.store.add("Vercel")
    #expect(await bench.relaunched().store.words.map(\.term) == ["Vercel"])
    #expect(try bench.keptFiles() == [contents])
  }

  @Test func readsAFileThatWasRepaired() async throws {
    let bench = Bench()
    defer { bench.remove() }
    try bench.write("not json")
    await bench.store.load()
    try bench.write(#"{"version": 1, "vocabulary": {"entries": [{"term": "Vercel"}]}}"#)
    await bench.store.load()
    #expect(bench.store.state == .ready)
    #expect(bench.store.words.map(\.term) == ["Vercel"])
  }

  /// Both reads are asked for at once, and the file is repaired when the first one has failed.
  @Test func aSlowFailedReadDoesNotTakeAwayAReadyVocabulary() async throws {
    let bench = Bench()
    defer { bench.remove() }
    try bench.write("not json")
    let file = VocabularyFile(folder: bench.folder)
    withObservationTracking {
      _ = bench.store.state
    } onChange: {
      try? file.save(Vocabulary(entries: [.init(term: "Vercel")]))
    }
    let slow = Task { await bench.store.load() }
    let next = Task { await bench.store.load() }
    await slow.value
    await next.value
    #expect(bench.store.state == .ready)
    #expect(bench.store.add("Figma") != nil)
    #expect(bench.store.words.map(\.term) == ["Figma", "Vercel"])
  }

  @Test func startingOverDoesNotLoseAFileThatIsBeingRead() async throws {
    let bench = Bench()
    defer { bench.remove() }
    try bench.write("not json")
    await bench.store.load()
    try bench.write(#"{"version": 1, "vocabulary": {"entries": [{"term": "Vercel"}]}}"#)
    // The main actor runs these in order, so starting over is asked for before the read ends.
    let read = Task { await bench.store.load() }
    let startOver = Task { await bench.store.startOver() }
    await read.value
    await startOver.value
    #expect(bench.store.words.map(\.term) == ["Vercel"])
    #expect(try bench.keptFiles().isEmpty)
    #expect(await bench.relaunched().store.words.map(\.term) == ["Vercel"])
  }

  @Test func saysWhenAChangeIsNotSavedAndSavesItLater() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    // A file where the folder must be.
    try Data().write(to: bench.folder)
    bench.store.add("Vercel")
    await bench.store.finish()
    #expect(!bench.store.isSaved)
    try FileManager.default.removeItem(at: bench.folder)
    bench.store.save()
    #expect(await bench.relaunched().store.words.map(\.term) == ["Vercel"])
    #expect(bench.store.isSaved)
  }

  /// `isSaved` turns true inside the save of "Vercel", so "Figma" always comes before that save ends.
  @Test func aChangeMadeDuringASaveIsSavedToo() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    try Data().write(to: bench.folder)
    bench.store.add("Vercel")
    await bench.store.finish()
    #expect(!bench.store.isSaved)
    try FileManager.default.removeItem(at: bench.folder)

    let store = bench.store
    withObservationTracking {
      _ = store.isSaved
    } onChange: {
      MainActor.assumeIsolated { _ = store.add("Figma", wrongSpellings: ["figmo"]) }
    }
    store.save()
    await store.finish()
    #expect(store.words.map(\.term) == ["Figma", "Vercel"])
    #expect(try await bench.dictate("otwórz figmo") == "otwórz Figma")
    #expect(await bench.relaunched().store.words.map(\.term) == ["Figma", "Vercel"])
  }

  @Test func undoOfADeleteMergesIntoAWordThatWasAddedAgain() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let id = try #require(bench.store.add("Cursor", wrongSpellings: ["kursor", "kerser"]))
    let deleted = try #require(bench.store.delete(id))
    bench.store.add("cursor", wrongSpellings: ["Kerser"])
    bench.store.restore(deleted)
    #expect(
      await bench.relaunched().store.words.map(\.entry)
        == [.init(term: "cursor", wrongSpellings: ["Kerser", "kursor"])])
  }

  @Test func startsOverWhenTheUnreadableFileIsGone() async throws {
    let bench = Bench()
    defer { bench.remove() }
    try bench.write("not json")
    await bench.store.load()
    try FileManager.default.removeItem(at: bench.fileURL)
    await bench.store.startOver()
    #expect(bench.store.state == .ready)
    #expect(bench.store.isSaved)
  }

  @Test func saysWhenTheUnreadableFileCannotBeSetAside() async throws {
    let bench = Bench()
    defer {
      bench.lockFile(false)
      bench.remove()
    }
    try bench.write("not json")
    await bench.store.load()
    bench.lockFile(true)
    await bench.store.startOver()
    #expect(bench.store.state == .unreadable(.damaged))
    #expect(!bench.store.isSaved)

    bench.lockFile(false)
    try bench.write(#"{"version": 1, "vocabulary": {"entries": []}}"#)
    await bench.store.load()
    #expect(bench.store.state == .ready)
    #expect(bench.store.isSaved)
  }

  @Test(arguments: ["not json", #"{"version": 2, "terms": ["Vercel"]}"#])
  func keepsAFileThatWasDamagedWhileItRuns(contents: String) async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("Vercel")
    await bench.store.finish()
    try bench.write(contents)
    bench.store.add("Figma")
    #expect(await bench.relaunched().store.words.map(\.term) == ["Figma", "Vercel"])
    #expect(try bench.keptFiles() == [contents])
  }
}
