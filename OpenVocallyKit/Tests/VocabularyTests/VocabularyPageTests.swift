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
}
