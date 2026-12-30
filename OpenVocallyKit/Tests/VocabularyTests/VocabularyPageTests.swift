import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

@MainActor @Suite struct VocabularyPageTests {
  private func bench(_ entries: [Vocabulary.Entry] = []) async throws -> Bench {
    let bench = try Bench()
    try VocabularyFile(folder: bench.folder).save(Vocabulary(entries: entries))
    await bench.store.load()
    return bench
  }

  private func teach(_ bench: Bench, _ right: String, always: Bool = false) async {
    bench.page.right = right
    await bench.page.foresee()
    bench.page.always = always
    await bench.page.teach()
    await bench.store.finish()
  }

  @Test func addsAWordAndOpensOneThatExists() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    bench.page.newWord = "GitHub"
    bench.page.add()
    #expect(bench.page.note == .added("GitHub"))
    #expect(bench.page.newWord.isEmpty)
    #expect(bench.page.openWord == nil)
    bench.page.newWord = "github"
    bench.page.add()
    #expect(bench.page.note == .exists("GitHub"))
    #expect(bench.page.openWord == (try bench.id("GitHub")))
    #expect(bench.store.words.count == 1)
  }

  @Test func findsAWordByItsTermOrASpelling() async throws {
    let bench = try await bench([
      .init(term: "Vercel", soundsLike: ["wersel"]), .init(term: "Żabka"), .init(term: "Figma"),
    ])
    defer { bench.remove() }
    let searches = [
      ("wers", ["Vercel"]), (" zab ", ["Żabka"]), ("x", []), (" ", ["Figma", "Vercel", "Żabka"]),
    ]
    for (query, found) in searches {
      bench.page.query = query
      #expect(bench.page.words.map(\.term) == found)
    }
  }

  @Test func stepsThroughTheWordsItShows() async throws {
    let bench = try await bench([.init(term: "Figma"), .init(term: "GitHub"), .init(term: "Vercel")])
    defer { bench.remove() }
    let first = try #require(bench.page.word(after: nil))
    #expect(first == (try bench.id("Figma")))
    #expect(bench.page.word(after: first) == (try bench.id("GitHub")))
    #expect(bench.page.word(after: first, by: -1) == nil)
  }

  @Test func teachesAMisheardWord() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    try await bench.dictate("Otwórz reykast, proszę.")
    try bench.pick("reykast")
    #expect(bench.page.heard == "reykast")
    await teach(bench, "Raycast")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Raycast", soundsLike: ["reykast"])])
    #expect(bench.page.taught?.effect == .replaces)
    #expect(bench.page.dictation?.text.text == "Otwórz Raycast, proszę.")
    #expect(bench.page.dictation?.isNewReading == true)
    #expect(try await bench.dictate("I reykast.") == "I Raycast.")
    #expect(bench.page.dictation?.isNewReading == false)
  }

  @Test func teachesSeveralWordsAsOne() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    try await bench.dictate("Tutaj jest use state do poprawy.")
    try bench.pick("use", "state")
    await teach(bench, "useState")
    #expect(bench.store.words.map(\.entry) == [.init(term: "useState", soundsLike: ["use state"])])
    #expect(bench.page.dictation?.text.text == "Tutaj jest useState do poprawy.")
  }

  @Test func addsTheSpellingToTheWordThatHasTheTerm() async throws {
    let bench = try await bench([.init(term: "Vercel", soundsLike: ["versal"])])
    defer { bench.remove() }
    try await bench.dictate("na reykast")
    try bench.pick("reykast")
    await teach(bench, "vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["versal", "reykast"])])
  }

  @Test func warnsThatAnOrdinaryWordStays() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    try await bench.dictate("Otwórz kursor.")
    try bench.pick("kursor")
    bench.page.right = "Cursor"
    await bench.page.foresee()
    #expect(bench.page.effect == .isOrdinary)
    await bench.page.teach()
    await bench.store.finish()
    #expect(bench.page.taught?.effect == .isOrdinary)
    #expect(bench.page.dictation?.text.text == "Otwórz kursor.")

    try bench.pick("kursor")
    await teach(bench, "Cursor", always: true)
    #expect(bench.page.taught?.effect == .replaces)
    #expect(bench.store.words.map(\.entry) == [.init(term: "Cursor", soundsLike: ["kursor"], always: true)])
    #expect(bench.page.dictation?.text.text == "Otwórz Cursor.")
  }

  @Test func saysWhenNothingCanReplaceThePickedWords() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    try await bench.dictate("To jest ej, wiesz.")
    try bench.pick("ej")
    bench.page.right = "AI"
    await bench.page.foresee()
    #expect(bench.page.effect == TeachingEffect.none)
  }

  @Test func showsWhatWasHeardWhereItChangedAWord() async throws {
    let bench = try await bench([.init(term: "Vercel", soundsLike: ["wersel"])])
    defer { bench.remove() }
    try await bench.dictate("Wrzuć (na wersel's) dziś.")
    #expect(bench.page.dictation?.text.words.map(\.term) == [nil, nil, "Vercel", nil])
    try bench.pick("Vercel")
    #expect(bench.page.changedTerm == "Vercel")
    #expect(bench.page.heard == "wersel")
    bench.page.right = "Other"
    #expect(bench.page.lesson == nil)
    bench.page.openChangedWord()
    #expect(bench.page.openWord == (try bench.id("Vercel")))
    #expect(bench.page.pick == nil)
  }

  @Test func showsHistoryWithoutMarksAfterARelaunch() async throws {
    let bench = try await bench([.init(term: "Vercel", soundsLike: ["wersel"])])
    defer { bench.remove() }
    let pasted = try await bench.dictate("Na wersel i reykast.")
    let next = try await bench.relaunched()
    #expect(next.page.dictation == nil)
    next.store.historyShows(pasted)
    #expect(next.page.dictation?.text.text == "Na Vercel i reykast.")
    #expect(next.page.dictation?.text.words.contains { $0.term != nil } == false)
    try next.pick("reykast")
    await teach(next, "Raycast")
    #expect(next.page.dictation?.text.text == "Na Vercel i Raycast.")
    next.store.historyShows(nil)
    #expect(next.page.dictation == nil)
  }

  @Test func keepsThePickedWordsWhenTheRightFormIsDictated() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    try await bench.dictate("Otwórz reykast.")
    try bench.pick("reykast")
    try await bench.dictate("Raycast")
    #expect(bench.page.heard == "reykast")
    await teach(bench, "Raycast")
    #expect(bench.store.words.map(\.soundsLike) == [["reykast"]])
    #expect(bench.page.dictation?.text.text == "Raycast")
  }
}
