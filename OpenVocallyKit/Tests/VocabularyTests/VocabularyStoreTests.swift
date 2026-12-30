import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

@MainActor @Suite struct VocabularyStoreTests {
  @Test func isOnAndEmptyAtFirstAndWritesNoFile() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.isOn)
    #expect(bench.store.words.isEmpty)
    #expect(try await bench.dictate("Wrzuć to na wersel.") == "Wrzuć to na wersel.")
    #expect(!FileManager.default.fileExists(atPath: bench.fileURL.path))
  }

  @Test func anAddedWordCorrectsTheNextDictationAndSurvivesARelaunch() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("  Vercel ")
    bench.store.addSpelling("wersel", to: try bench.id("Vercel"))
    #expect(try await bench.dictate("Wrzuć to na wersel.") == "Wrzuć to na Vercel.")

    let next = try await bench.relaunched()
    #expect(next.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["wersel"])])
    #expect(try await next.dictate("Wrzuć to na wersel.") == "Wrzuć to na Vercel.")
  }

  @Test func eachEditChangesTheNextDictation() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("Vercel")
    let id = try bench.id("Vercel")
    bench.store.addSpelling("kursor", to: id)
    #expect(try await bench.dictate("otwórz kursor") == "otwórz kursor")
    bench.store.setAlways(true, for: id)
    #expect(try await bench.dictate("otwórz kursor") == "otwórz Vercel")
    bench.store.rename(id, to: "Cursor")
    #expect(try await bench.dictate("otwórz kursor") == "otwórz Cursor")
    bench.store.removeSpelling("kursor", from: id)
    bench.store.setAlways(false, for: id)
    #expect(try await bench.dictate("otwórz kursor") == "otwórz kursor")
    let deleted = try #require(bench.store.delete(id))
    #expect(try await bench.relaunched().store.words.isEmpty)
    bench.store.restore(deleted)
    #expect(try await bench.relaunched().store.words.map(\.term) == ["Cursor"])
  }

  @Test func turningItOffLeavesDictationsAloneAndKeepsTheWords() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.add("Vercel")
    bench.store.addSpelling("wersel", to: try bench.id("Vercel"))
    bench.store.isOn = false
    #expect(try await bench.dictate("na wersel") == "na wersel")

    let next = try await bench.relaunched()
    #expect(!next.store.isOn)
    #expect(try await next.dictate("na wersel") == "na wersel")
    next.store.isOn = true
    #expect(try await next.dictate("na wersel") == "na Vercel")
  }

  @Test func teachesANewWordFromWhatWasHeard() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    #expect(bench.store.teach("use state", as: " useState ") == (try bench.id("useState")))
    #expect(bench.store.words.map(\.entry) == [.init(term: "useState", soundsLike: ["use state"])])
    #expect(try await bench.dictate("Tutaj jest use state do poprawy.") == "Tutaj jest useState do poprawy.")
  }

  @Test func teachesTheWordThatHasTheTermOneMoreSpelling() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.teach("versal", as: "Vercel")
    bench.store.teach("reykast", as: "vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["versal", "reykast"])])
  }

  @Test func teachesOnlyTheWordWhenWhatWasHeardIsTooShort() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    bench.store.teach("ej", as: "AI")
    #expect(bench.store.words.map(\.entry) == [.init(term: "AI")])
    #expect(bench.store.teach("ej aj", as: "!") == nil)
  }

  @Test func manyQuickChangesEndWithTheLastOneOnDisk() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    for number in 0..<50 { bench.store.add("Term\(number)") }
    bench.store.delete(try bench.id("Term7"))
    #expect(try await bench.relaunched().store.words.count == 49)
  }

  @Test func aTermOrARenameThatExistsInAnotherCaseIsTaken() async throws {
    let bench = try Bench()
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
    let bench = try Bench()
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
    let bench = try Bench()
    defer { bench.remove() }
    try bench.write(contents)
    await bench.store.load()
    #expect(bench.store.state == .unreadable(reason))
    #expect(bench.store.add("Vercel") == nil)
    bench.store.isOn = false
    bench.store.isOn = true
    await bench.store.finish()
    #expect(try String(contentsOf: bench.fileURL, encoding: .utf8) == contents)

    await bench.store.startOver()
    bench.store.add("Vercel")
    #expect(try await bench.relaunched().store.words.map(\.term) == ["Vercel"])
    let kept = try FileManager.default.contentsOfDirectory(at: bench.folder, includingPropertiesForKeys: nil)
      .filter { $0.lastPathComponent != "vocabulary.json" }
    #expect(try kept.map { try String(contentsOf: $0, encoding: .utf8) } == [contents])
  }

  @Test func readsAFileThatWasRepaired() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    try bench.write("not json")
    await bench.store.load()
    try bench.write(#"{"version": 1, "vocabulary": {"entries": [{"term": "Vercel"}]}}"#)
    await bench.store.load()
    #expect(bench.store.state == .ready)
    #expect(bench.store.words.map(\.term) == ["Vercel"])
  }

  @Test func saysWhenAChangeIsNotSavedAndSavesItLater() async throws {
    let bench = try Bench()
    defer { bench.remove() }
    await bench.store.load()
    // A file where the folder must be.
    try Data().write(to: bench.folder)
    bench.store.add("Vercel")
    await bench.store.finish()
    #expect(!bench.store.isSaved)
    try FileManager.default.removeItem(at: bench.folder)
    bench.store.save()
    #expect(try await bench.relaunched().store.words.map(\.term) == ["Vercel"])
    #expect(bench.store.isSaved)
  }
}
