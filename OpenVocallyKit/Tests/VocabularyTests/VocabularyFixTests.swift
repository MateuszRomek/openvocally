import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

@MainActor @Suite struct VocabularyFixTests {
  private let transcript =
    "Wrzuć to na wersel, otwórz kursor i Klod's plan.\nPotem use state jest do poprawy."

  private func bench(_ entries: [Vocabulary.Entry] = []) async throws -> Bench {
    let bench = Bench(misheard: ["wersel", "klod", "Klod", "vercel", "Versel", "versel"])
    try VocabularyFile(folder: bench.folder).save(Vocabulary(entries: entries))
    await bench.store.load()
    return bench
  }

  private func fix(_ selected: String, _ bench: Bench) -> VocabularyFix? {
    VocabularyFix((transcript as NSString).range(of: selected), in: transcript, for: bench.store)
  }

  @Test(arguments: [
    ("wersel", "wersel"), (" wersel, ", "wersel"), ("ersel", "wersel"), ("use state", "use state"),
    ("Wrzuć to na wersel", "Wrzuć to na wersel"), ("Klod's", "Klod"), ("Klo", "Klod"),
    ("wersel, otwórz", nil), ("Wrzuć to na wersel, otwórz", nil), ("otwórz kursor i Klod's plan", nil),
    ("plan.\nPotem", nil), (", ", nil), ("to", nil), ("", nil),
  ])
  func hearsUpToFourWholeWords(selected: String, heard: String?) async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = fix(selected, bench)
    #expect(fix?.heard == heard)
    #expect(fix.map { (transcript as NSString).substring(with: $0.range) } == heard)
  }

  @Test func teachesTheNextDictation() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("wersel", bench))
    #expect(await fix.save() == nil)
    fix.right = " Vercel "
    await fix.check()
    #expect(fix.ordinaryFor == nil)
    #expect(bench.store.words.isEmpty)
    #expect(await fix.save() == "Vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["wersel"])])
    #expect(try await bench.dictate("na wersel") == "na Vercel")
  }

  @Test func joinsAWordThatExists() async throws {
    let bench = try await bench([.init(term: "Vercel", soundsLike: ["versel"])])
    defer { bench.remove() }
    let fix = try #require(fix("wersel", bench))
    fix.right = "vercel"
    #expect(await fix.save() == "Vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["versel", "wersel"])])
  }

  @Test func addsTheWordAloneWhenItIsRightAlready() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("kursor", bench))
    fix.right = "kursor"
    #expect(await fix.save() == "kursor")
    #expect(bench.store.words.map(\.entry) == [.init(term: "kursor")])
  }

  @Test func offersToAlwaysReplaceAnOrdinaryWord() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("kursor", bench))
    fix.right = "Cursor"
    #expect(await fix.save() == nil)
    #expect(fix.ordinaryFor == "Cursor")
    #expect(bench.store.words.isEmpty)
    fix.always = true
    #expect(await fix.save() == "Cursor")
    #expect(
      bench.store.words.map(\.entry) == [.init(term: "Cursor", soundsLike: ["kursor"], always: true)])
    #expect(try await bench.dictate("otwórz kursor") == "otwórz Cursor")
  }

  @Test func savesAnOrdinaryWordWithoutTheChoiceOnceItWasShown() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("kursor", bench))
    fix.right = "Cur"
    await fix.check()
    fix.right = "Cursor"
    #expect(await fix.save() == "Cursor")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Cursor", soundsLike: ["kursor"])])
  }

  @Test func offersNothingForAWordThatAlwaysReplaces() async throws {
    let bench = try await bench([.init(term: "Cursor", always: true)])
    defer { bench.remove() }
    let fix = try #require(fix("kursor", bench))
    fix.right = "cursor"
    #expect(await fix.save() == "Cursor")
    #expect(
      bench.store.words.map(\.entry) == [.init(term: "Cursor", soundsLike: ["kursor"], always: true)])
  }

  @Test(arguments: [
    Vocabulary.Entry(term: "Aa", soundsLike: ["Wersel"]), Vocabulary.Entry(term: "wersel"),
  ])
  func saysWhichWordHasTheSpellingAlready(other: Vocabulary.Entry) async throws {
    let bench = try await bench([other])
    defer { bench.remove() }
    let fix = try #require(fix("wersel", bench))
    fix.right = "Zz"
    #expect(await fix.save() == nil)
    #expect(fix.owner == other.term)
    #expect(bench.store.words.map(\.entry) == [other])
  }

  @Test func isNotThereWithoutAVocabularyThatCanChange() async throws {
    let bench = Bench()
    defer { bench.remove() }
    #expect(fix("wersel", bench) == nil)
    try bench.write("not json")
    await bench.store.load()
    #expect(fix("wersel", bench) == nil)
  }
}
