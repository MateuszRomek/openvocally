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

  @Test func addingAWordEndsTheSearch() async throws {
    let bench = try await bench([.init(term: "Figma")])
    defer { bench.remove() }
    bench.page.query = "fig"
    bench.page.newWord = "!"
    bench.page.add()
    #expect(bench.page.query == "fig")
    bench.page.newWord = "Vercel"
    bench.page.add()
    #expect(bench.page.words.map(\.term) == ["Figma", "Vercel"])
  }

  @Test func renamesTheOpenWord() async throws {
    let bench = try await bench([.init(term: "Figma")])
    defer { bench.remove() }
    bench.page.openWord = try bench.id("Figma")
    #expect(bench.page.typedTerm == "Figma")
    bench.page.typedTerm = " FigJam "
    bench.page.rename()
    #expect(bench.page.typedTerm == "FigJam")
    #expect(bench.store.words.map(\.term) == ["FigJam"])
    bench.page.typedTerm = " "
    bench.page.rename()
    #expect(bench.page.typedTerm == "FigJam")
  }

  @Test func renamingToAWordThatExistsOpensIt() async throws {
    let bench = try await bench([.init(term: "Figma"), .init(term: "Vercel")])
    defer { bench.remove() }
    bench.page.openWord = try bench.id("Figma")
    bench.page.typedTerm = "vercel"
    bench.page.rename()
    #expect(bench.page.openWord == (try bench.id("Vercel")))
    #expect(bench.page.typedTerm == "Vercel")
    #expect(bench.page.note == .exists("Vercel"))
    #expect(bench.store.words.map(\.term) == ["Figma", "Vercel"])
  }

  @Test func keepsATypedTermWhenTheWordClosesOrTheAppQuits() async throws {
    let bench = try await bench([.init(term: "Figma"), .init(term: "Vercel")])
    defer { bench.remove() }
    bench.page.openWord = try bench.id("Figma")
    bench.page.typedTerm = "FigJam"
    bench.page.openWord = try bench.id("Vercel")
    bench.page.typedTerm = "Vercel AI"
    await bench.page.finish()
    #expect(await bench.relaunched().store.words.map(\.term) == ["FigJam", "Vercel AI"])
  }

  @Test func saysOnlyWhatADictationFixes() async throws {
    let bench = try await bench([
      .init(term: "Cursor", soundsLike: ["kursor"]), .init(term: "Versal", soundsLike: ["wersel"]),
      .init(term: "Vercel", soundsLike: ["reykast", "wersel"]),
    ])
    defer { bench.remove() }
    func fixes() -> [[String]] { bench.page.words.map(bench.page.fixes) }
    #expect(fixes() == [[], [], []])
    await bench.page.checkFixes()
    #expect(fixes() == [[], ["reykast", "wersel"], []])
    bench.store.setAlways(true, "kursor", for: try bench.id("Cursor"))
    await bench.page.checkFixes()
    #expect(fixes() == [["kursor"], ["reykast", "wersel"], []])
  }
}
