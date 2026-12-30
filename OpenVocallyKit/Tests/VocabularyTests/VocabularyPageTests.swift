import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

@MainActor @Suite struct VocabularyPageTests {
  private func bench(_ entries: [Vocabulary.Entry] = []) async throws -> Bench {
    let bench = Bench()
    try VocabularyFile(folder: bench.folder).save(Vocabulary(entries: entries))
    await bench.store.load()
    return bench
  }

  @Test func addsAWord() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let page = bench.page
    func add(_ term: String) -> VocabularyPage.Note? {
      page.newTerm = term
      page.add()
      return page.note
    }
    #expect(add(" GitHub ") == .added("GitHub"))
    #expect(page.newTerm.isEmpty)
    #expect(page.lastAdded == (try bench.id("GitHub")))
    #expect(add("Vercel") == .added("Vercel"))
    #expect(page.lastAdded == (try bench.id("Vercel")))
    #expect(add("github") == .exists("GitHub"))
    #expect(page.lastAdded == nil)
    page.newTerm = "V"
    #expect(page.note == nil)
    #expect(add("!") == nil)
    #expect(page.newTerm == "!")
    #expect(bench.store.words.map(\.entry) == [.init(term: "GitHub"), .init(term: "Vercel")])
  }

  @Test func findsAWordByItsTermOrASpelling() async throws {
    let bench = try await bench([
      .init(term: "Vercel", wrongSpellings: ["wersel"]), .init(term: "Żabka"), .init(term: "Figma"),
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

  @Test func addingAWordEndsTheSearch() async throws {
    let bench = try await bench([.init(term: "Figma")])
    defer { bench.remove() }
    bench.page.query = "fig"
    bench.page.newTerm = "!"
    bench.page.add()
    #expect(bench.page.query == "fig")
    bench.page.newTerm = "Vercel"
    bench.page.add()
    #expect(bench.page.words.map(\.term) == ["Figma", "Vercel"])
  }

  @Test func editsTheWordInPlace() async throws {
    let bench = try await bench([.init(term: "Figma", wrongSpellings: ["figmar"]), .init(term: "Vercel")])
    defer { bench.remove() }
    let page = bench.page
    let figma = try bench.id("Figma")
    page.begin(.init(word: figma, side: .term))
    #expect(page.typed == "Figma")
    page.typed = " FigJam "
    #expect(page.submit() == figma)
    #expect(page.edit == nil)
    page.begin(.init(word: figma, side: .term))
    page.typed = " "
    #expect(page.submit() == figma)
    page.begin(.init(word: figma, side: .term))
    page.typed = "Nonsense"
    page.cancelEdit()
    #expect(bench.store.words.map(\.term) == ["FigJam", "Vercel"])
    page.begin(.init(word: figma, side: .term))
    page.typed = "vercel"
    #expect(page.submit() == (try bench.id("Vercel")))
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", wrongSpellings: ["figmar"])])
  }

  @Test func editsTheWrongSpellingsAsAList() async throws {
    let bench = try await bench([
      .init(term: "Claude", wrongSpellings: ["klod", "klołd"]), .init(term: "Figma"),
    ])
    defer { bench.remove() }
    let page = bench.page
    let place = VocabularyPage.Edit(word: try bench.id("Claude"), side: .wrongSpellings)
    func spellings() -> [String]? { bench.store.word(named: "Claude")?.wrongSpellings }
    page.begin(place)
    #expect(page.typed == "klod, klołd")
    page.typed = "klod,cloud"
    #expect(page.submit() == place.word)
    #expect(spellings() == ["klod", "cloud"])

    page.begin(place)
    page.typed = "klod, ej"
    #expect(page.submit() == nil)
    #expect(page.edit == place)
    #expect(page.refused?.refusal == .tooShort("ej"))
    #expect(spellings() == ["klod", "cloud"])
    page.endEdit()
    #expect(spellings() == ["klod"])
    #expect(page.refused?.refusal == .tooShort("ej"))

    page.begin(place)
    page.typed = "klod, foo/bar, Figma"
    #expect(page.submit() == nil)
    #expect(page.refused?.refusal == .hasSymbols("foo/bar"))
    page.typed = "klod, Figma"
    #expect(page.submit() == nil)
    #expect(page.refused?.refusal == .isWord("Figma"))
    page.cancelEdit()

    page.begin(place)
    #expect(page.refused == nil)
    page.typed = " "
    #expect(page.submit() == place.word)
    #expect(spellings() == [])
  }

  @Test func aSpellingMayHaveExtraSpaces() async throws {
    let bench = try await bench([.init(term: "GitHub")])
    defer { bench.remove() }
    bench.page.begin(.init(word: try bench.id("GitHub"), side: .wrongSpellings))
    bench.page.typed = "git   hab"
    #expect(bench.page.submit() != nil)
    #expect(bench.store.words.map(\.wrongSpellings) == [["git hab"]])
  }

  @Test func keepsWhatIsTypedWhenThePageChanges() async throws {
    let bench = try await bench([.init(term: "Vercel")])
    defer { bench.remove() }
    bench.page.begin(.init(word: try bench.id("Vercel"), side: .wrongSpellings))
    bench.page.typed = "wersel, ej"
    bench.page.close()
    #expect(bench.page.edit == nil)
    #expect(bench.page.refused == nil)
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", wrongSpellings: ["wersel"])])
  }

  @Test(arguments: [
    (
      VocabularyPage.Side.wrongSpellings, "wersel, versel",
      Vocabulary.Entry(term: "Vercel", wrongSpellings: ["wersel", "versel"])
    ),
    (.term, "Zed", .init(term: "Zed", wrongSpellings: ["wersel"])),
    (.term, "figma", .init(term: "Figma", wrongSpellings: ["wersel"])),
  ])
  func undoOfADeleteDuringAnEditBringsBackWhatWasTyped(
    side: VocabularyPage.Side, typed: String, entry: Vocabulary.Entry
  ) async throws {
    let bench = try await bench([.init(term: "Figma"), .init(term: "Vercel", wrongSpellings: ["wersel"])])
    defer { bench.remove() }
    let page = bench.page
    let id = try bench.id("Vercel")
    page.begin(.init(word: id, side: side))
    page.typed = typed
    let deleted = try #require(page.delete(id))
    #expect(page.edit == nil)
    #expect(!bench.store.words.contains { $0.term == entry.term })
    bench.store.restore(deleted)
    #expect(bench.store.word(named: entry.term)?.entry == entry)
  }

  @Test func deletingAnotherWordKeepsTheEditOpen() async throws {
    let bench = try await bench([.init(term: "Figma"), .init(term: "Vercel")])
    defer { bench.remove() }
    let place = VocabularyPage.Edit(word: try bench.id("Figma"), side: .term)
    bench.page.begin(place)
    bench.page.typed = "FigJam"
    bench.page.delete(try bench.id("Vercel"))
    #expect(bench.page.edit == place)
    #expect(bench.page.typed == "FigJam")
  }

  @Test func keepsWhatIsTypedWhenAnotherSideOpensOrTheAppQuits() async throws {
    let bench = try await bench([.init(term: "Figma"), .init(term: "Vercel")])
    defer { bench.remove() }
    let page = bench.page
    page.begin(.init(word: try bench.id("Figma"), side: .term))
    page.typed = "FigJam"
    page.begin(.init(word: try bench.id("Vercel"), side: .wrongSpellings))
    page.typed = "wersel"
    await page.finish()
    #expect(
      await bench.relaunched().store.words.map(\.entry)
        == [.init(term: "FigJam"), .init(term: "Vercel", wrongSpellings: ["wersel"])])
  }
}
