import Foundation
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
    bench.store.teach(["wersel"], as: "  Vercel ")
    #expect(try await bench.dictate("Wrzuć to na wersel.") == "Wrzuć to na Vercel.")

    let next = await bench.relaunched()
    #expect(next.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["wersel"])])
    #expect(try await next.dictate("Wrzuć to na wersel.") == "Wrzuć to na Vercel.")
  }

  @Test func eachEditChangesTheNextDictation() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let id = try #require(bench.store.teach(["kursor"], as: "Vercel"))
    #expect(try await bench.dictate("otwórz kursor") == "otwórz Vercel")
    bench.store.rename(id, to: "Cursor")
    #expect(try await bench.dictate("otwórz kursor, cursor") == "otwórz Cursor, cursor")
    bench.store.spell(id, ["cursor"])
    #expect(try await bench.dictate("otwórz kursor, cursor") == "otwórz kursor, Cursor")
    bench.store.spell(id, [])
    #expect(try await bench.dictate("otwórz kursor, cursor") == "otwórz kursor, cursor")
    let deleted = try #require(bench.store.delete(id))
    #expect(await bench.relaunched().store.words.isEmpty)
    bench.store.restore(deleted)
    #expect(await bench.relaunched().store.words.map(\.term) == ["Cursor"])
  }

  @Test func teachesANewWordFromWhatWasHeard() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.teach(["use state"], as: " useState ") == (try bench.id("useState")))
    #expect(bench.store.words.map(\.entry) == [.init(term: "useState", soundsLike: ["use state"])])
    #expect(try await bench.dictate("Tutaj jest use state do poprawy.") == "Tutaj jest useState do poprawy.")
  }

  @Test func teachesTheWordThatHasTheTermOneMoreSpelling() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.teach(["versal"], as: "Vercel")
    bench.store.teach(["reykast"], as: "vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["versal", "reykast"])])
  }

  @Test func teachesOnlyTheWordWhenWhatWasHeardIsTooShort() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.teach(["ej"], as: "AI")
    #expect(bench.store.words.map(\.entry) == [.init(term: "AI")])
    #expect(bench.store.teach(["ej aj"], as: "!") == nil)
  }

  @Test func manyQuickChangesEndWithTheLastOneOnDisk() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    for number in 0..<50 { bench.store.teach(as: "Term\(number)") }
    bench.store.delete(try bench.id("Term7"))
    #expect(await bench.relaunched().store.words.count == 49)
  }

  @Test func aTermInAnotherCaseIsTheSameWord() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let github = try #require(bench.store.teach(["githab"], as: "GitHub"))
    #expect(bench.store.teach(as: "github") == github)
    #expect(bench.store.rename(github, to: "Github") == github)
    #expect(bench.store.words.map(\.entry) == [.init(term: "Github", soundsLike: ["githab"])])
  }

  @Test func aRenameToAWordThatExistsMergesThem() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let cursor = try #require(bench.store.teach(["kursor"], as: "Cursor"))
    let typo = try #require(bench.store.teach(["kerser"], as: "Cursro"))
    #expect(bench.store.rename(typo, to: "cursor") == cursor)
    #expect(bench.store.words.map(\.entry) == [.init(term: "Cursor", soundsLike: ["kursor", "kerser"])])
  }

  @Test func aSpellingBelongsToTheLatestWord() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let versal = try #require(bench.store.teach(["wersel", "wersal"], as: "Versal"))
    let vercel = try #require(bench.store.teach(as: "Vercel"))
    bench.store.spell(vercel, ["Wersel"])
    #expect(bench.store.words.map(\.soundsLike) == [["Wersel"], ["wersal"]])
    let deleted = try #require(bench.store.delete(versal))
    bench.store.teach(as: "Wersal")
    bench.store.restore(deleted)
    #expect(bench.store.words.map(\.soundsLike) == [["Wersel"], [], []])
    bench.store.rename(vercel, to: "Wersel")
    #expect(bench.store.words.map(\.soundsLike) == [[], [], []])
  }

  @Test func leavesOutWhatHasNoEffect() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.teach(as: " ") == nil)
    #expect(bench.store.teach(as: "++") == nil)
    bench.store.teach(as: "Figma")
    let id = try #require(bench.store.teach(as: "AI"))
    bench.store.spell(id, ["ej", "ej  aj", "Ej aj", "AI", "figma", "one two three four five"])
    #expect(bench.store.word(named: "AI")?.soundsLike == ["ej aj"])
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
    #expect(bench.store.teach(as: "Vercel") == nil)
    bench.store.save()
    await bench.store.finish()
    #expect(try String(contentsOf: bench.fileURL, encoding: .utf8) == contents)

    await bench.store.startOver()
    bench.store.teach(as: "Vercel")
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

  /// The damaged file is large, so its read is still running when the next one is asked for and waits.
  @Test func aSlowFailedReadDoesNotTakeAwayAReadyVocabulary() async throws {
    let bench = Bench()
    defer { bench.remove() }
    try bench.write("[" + String(repeating: "0,", count: 10_000_000))
    let slow = Task { await bench.store.load() }
    try await Task.sleep(for: .milliseconds(50))
    try VocabularyFile(folder: bench.folder).save(Vocabulary(entries: [.init(term: "Vercel")]))
    await bench.store.load()
    #expect(bench.store.state == .ready)
    await slow.value
    #expect(bench.store.state == .ready)
    #expect(bench.store.teach(as: "Figma") != nil)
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
    bench.store.teach(as: "Vercel")
    await bench.store.finish()
    #expect(!bench.store.isSaved)
    try FileManager.default.removeItem(at: bench.folder)
    bench.store.save()
    #expect(await bench.relaunched().store.words.map(\.term) == ["Vercel"])
    #expect(bench.store.isSaved)
  }

  @Test func undoOfADeleteMergesIntoAWordThatWasAddedAgain() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let id = try #require(bench.store.teach(["kursor", "kerser"], as: "Cursor"))
    let deleted = try #require(bench.store.delete(id))
    bench.store.teach(["Kerser"], as: "cursor")
    bench.store.restore(deleted)
    #expect(
      await bench.relaunched().store.words.map(\.entry)
        == [.init(term: "cursor", soundsLike: ["Kerser", "kursor"])])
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
    bench.store.teach(as: "Vercel")
    await bench.store.finish()
    try bench.write(contents)
    bench.store.teach(as: "Figma")
    #expect(await bench.relaunched().store.words.map(\.term) == ["Figma", "Vercel"])
    #expect(try bench.keptFiles() == [contents])
  }
}
