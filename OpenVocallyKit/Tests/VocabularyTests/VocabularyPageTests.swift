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

  @Test func addsAWordWithItsWrongSpellings() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let page = bench.page
    func add(_ spellings: String, _ term: String) -> VocabularyPage.Note? {
      (page.newSpellings, page.newTerm) = (spellings, term)
      page.add()
      return page.note
    }
    #expect(add(" githab, git hab ,", "GitHub") == .added("GitHub"))
    #expect(page.newSpellings.isEmpty && page.newTerm.isEmpty)
    #expect(add("", "github") == .exists("GitHub"))
    #expect(add("gitab", "github") == .added("GitHub"))
    #expect(add("ej", "AI") == .refused(.tooShort("ej")))
    #expect(page.newSpellings == "ej" && page.newTerm == "AI")
    #expect(add("GitHub", "AI") == .refused(.isWord("GitHub")))
    #expect(
      bench.store.words.map(\.entry) == [.init(term: "GitHub", soundsLike: ["githab", "git hab", "gitab"])])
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
    let bench = try await bench([.init(term: "Figma", soundsLike: ["figmar"]), .init(term: "Vercel")])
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
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["figmar"])])
  }

  @Test func editsTheWrongSpellingsAsAList() async throws {
    let bench = try await bench([.init(term: "Claude", soundsLike: ["klod", "klołd"]), .init(term: "Figma")])
    defer { bench.remove() }
    let page = bench.page
    let place = VocabularyPage.Edit(word: try bench.id("Claude"), side: .spellings)
    func spellings() -> [String]? { bench.store.word(named: "Claude")?.soundsLike }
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
    #expect(page.refused == nil)
    page.typed = " "
    #expect(page.submit() == place.word)
    #expect(spellings() == [])
  }

  @Test func keepsWhatIsTypedWhenAnotherSideOpensOrTheAppQuits() async throws {
    let bench = try await bench([.init(term: "Figma"), .init(term: "Vercel")])
    defer { bench.remove() }
    let page = bench.page
    page.begin(.init(word: try bench.id("Figma"), side: .term))
    page.typed = "FigJam"
    page.begin(.init(word: try bench.id("Vercel"), side: .spellings))
    page.typed = "wersel"
    await page.finish()
    #expect(
      await bench.relaunched().store.words.map(\.entry)
        == [.init(term: "FigJam"), .init(term: "Vercel", soundsLike: ["wersel"])])
  }
}
