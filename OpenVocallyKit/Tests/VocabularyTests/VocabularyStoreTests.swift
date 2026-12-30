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
    bench.store.add("  Vercel ")
    bench.store.addSpelling("wersel", to: try bench.id("Vercel"))
    #expect(try await bench.dictate("Wrzuć to na wersel.") == "Wrzuć to na Vercel.")

    let next = await bench.relaunched()
    #expect(next.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["wersel"])])
    #expect(try await next.dictate("Wrzuć to na wersel.") == "Wrzuć to na Vercel.")
  }

  @Test func eachEditChangesTheNextDictation() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("Vercel")
    let id = try bench.id("Vercel")
    bench.store.addSpelling("kursor", to: id)
    #expect(try await bench.dictate("otwórz kursor") == "otwórz kursor")
    bench.store.setAlways(true, "kursor", for: id)
    #expect(try await bench.dictate("otwórz kursor") == "otwórz Vercel")
    bench.store.rename(id, to: "Cursor")
    #expect(try await bench.dictate("otwórz kursor") == "otwórz Cursor")
    bench.store.removeSpelling("kursor", from: id)
    #expect(try await bench.dictate("otwórz kursor") == "otwórz kursor")
    let deleted = try #require(bench.store.delete(id))
    #expect(await bench.relaunched().store.words.isEmpty)
    bench.store.restore(deleted)
    #expect(await bench.relaunched().store.words.map(\.term) == ["Cursor"])
  }

  @Test func alwaysBelongsToOneForm() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("Cursor")
    let id = try bench.id("Cursor")
    bench.store.addSpelling("kursor", to: id)
    bench.store.addSpelling("korsarz", to: id)
    func always() -> [String]? { bench.store.word(named: bench.store.words[0].term)?.entry.always }
    bench.store.setAlways(true, "kursor", for: id)
    #expect(try await bench.dictate("kursor, korsarz, cursor") == "Cursor, korsarz, cursor")
    bench.store.setAlways(true, "cursor", for: id)
    #expect(try await bench.dictate("kursor, korsarz, cursor") == "Cursor, korsarz, Cursor")
    #expect(await bench.relaunched().store.words.map(\.entry.always) == [["kursor", "cursor"]])
    bench.store.rename(id, to: "CURSOR")
    #expect(always() == ["kursor", "cursor"])
    bench.store.rename(id, to: "Cursor AI")
    #expect(always() == ["kursor"])
    let deleted = try #require(bench.store.delete(id))
    bench.store.restore(deleted)
    #expect(always() == ["kursor"])
    bench.store.removeSpelling("kursor", from: id)
    #expect(always() == [])
    bench.store.addSpelling("kursor", to: id)
    #expect(try await bench.dictate("kursor") == "kursor")
  }

  @Test func teachesANewWordFromWhatWasHeard() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.teach("use state", as: " useState ") == (try bench.id("useState")))
    #expect(bench.store.words.map(\.entry) == [.init(term: "useState", soundsLike: ["use state"])])
    #expect(try await bench.dictate("Tutaj jest use state do poprawy.") == "Tutaj jest useState do poprawy.")
  }

  @Test func teachesTheWordThatHasTheTermOneMoreSpelling() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.teach("versal", as: "Vercel")
    bench.store.teach("reykast", as: "vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["versal", "reykast"])])
  }

  @Test func teachesOnlyTheWordWhenWhatWasHeardIsTooShort() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.teach("ej", as: "AI")
    #expect(bench.store.words.map(\.entry) == [.init(term: "AI")])
    #expect(bench.store.teach("ej aj", as: "!") == nil)
  }

  @Test func manyQuickChangesEndWithTheLastOneOnDisk() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    for number in 0..<50 { bench.store.add("Term\(number)") }
    bench.store.delete(try bench.id("Term7"))
    #expect(await bench.relaunched().store.words.count == 49)
  }

  @Test func aTermOrARenameThatExistsInAnotherCaseIsTaken() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("GitHub")
    bench.store.add("Vercel")
    let github = try bench.id("GitHub")
    #expect(bench.store.add("github") == .taken(github))
    #expect(bench.store.rename(try bench.id("Vercel"), to: "GITHUB") == .taken(github))
    #expect(bench.store.rename(github, to: "Github") == .done(github))
    #expect(bench.store.words.map(\.term) == ["Github", "Vercel"])
  }

  @Test func refusesWhatHasNoEffect() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.add(" ") == nil)
    #expect(bench.store.add("++") == nil)
    bench.store.add("AI")
    let id = try bench.id("AI")
    #expect(!bench.store.addSpelling("ej", to: id))
    #expect(bench.store.addSpelling("ej aj", to: id))
    #expect(bench.store.addSpelling("Ej aj", to: id))
    #expect(bench.store.words.map(\.soundsLike) == [["ej aj"]])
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

  /// The damaged file is large, so its read ends long after the one that starts later.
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
    #expect(bench.store.add("Figma") != nil)
    #expect(bench.store.words.map(\.term) == ["Figma", "Vercel"])
  }

  /// The repaired file is large, so its read is still running when the user starts over.
  @Test func startingOverDoesNotLoseAFileThatIsBeingRead() async throws {
    let bench = Bench()
    defer { bench.remove() }
    try bench.write("not json")
    await bench.store.load()
    try bench.write(
      #"{"version": 1, "vocabulary": {"entries": [{"term": "Vercel"}]}}"#
        + String(repeating: " ", count: 20_000_000))
    let read = Task { await bench.store.load() }
    try await Task.sleep(for: .milliseconds(20))
    await bench.store.startOver()
    await read.value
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

  @Test func undoOfADeleteMergesIntoAWordThatWasAddedAgain() async throws {
    let bench = Bench()
    defer { bench.remove() }
    await bench.store.load()
    let id = try #require(bench.store.teach("kursor", as: "Cursor"))
    bench.store.addSpelling("kerser", to: id)
    bench.store.setAlways(true, "kursor", for: id)
    bench.store.setAlways(true, "cursor", for: id)
    let deleted = try #require(bench.store.delete(id))
    bench.store.teach("Kerser", as: "cursor")
    bench.store.restore(deleted)
    #expect(
      await bench.relaunched().store.words.map(\.entry)
        == [.init(term: "cursor", soundsLike: ["Kerser", "kursor"], always: ["kursor", "cursor"])])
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
