import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

@MainActor @Suite struct VocabularyFixTests {
  private let transcript =
    "Wrzuć to na wersel, otwórz kursor i Klod's plan.\nPotem use state jest do poprawy."

  private func bench(_ entries: [Vocabulary.Entry] = []) async throws -> Bench {
    let bench = Bench(misheard: [
      "wersel", "klod", "Klod", "vercel", "Versel", "versel", "wersela", "werselu",
    ])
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

  private func fix(_ selected: String, in transcript: String, _ bench: Bench) -> VocabularyFix? {
    VocabularyFix((transcript as NSString).range(of: selected), in: transcript, for: bench.store)
  }

  @Test func teachesTheNextDictation() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("wersel", bench))
    fix.right = " Vercel "
    await fix.check()
    #expect(fix.changesOrdinaryWords == nil)
    #expect(bench.store.words.isEmpty)
    #expect(await fix.save() == "Vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["wersel"])])
    #expect(try await bench.dictate("na wersel") == "na Vercel")
  }

  @Test(arguments: ["wersel", " wersel ", "", " ", "!"])
  func savesNothingForAnUnchangedOrUnusableField(right: String) async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("wersel", bench))
    #expect(fix.right == "wersel")
    fix.right = right
    #expect(fix.isUnchanged == (right != "!"))
    #expect(await fix.save() == nil)
    #expect(bench.store.words.isEmpty)
  }

  @Test func joinsAWordThatExists() async throws {
    let bench = try await bench([.init(term: "Vercel", soundsLike: ["versel"])])
    defer { bench.remove() }
    let fix = try #require(fix("wersel", bench))
    fix.right = "vercel"
    #expect(await fix.save() == "Vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Vercel", soundsLike: ["versel", "wersel"])])
  }

  @Test(arguments: [
    ("kursor", "Cursor", "Otwórz kursor."), ("cursor", "Cursor", "Open the cursor."),
    ("To nie", "Tony", "Mamy plan. To nie jest dobry pomysł."),
    ("use state", "useState", "We use state funds."), ("kursora", "Cursor", "Nie ma kursora dzisiaj."),
    ("line ear", "Linear", "Open line ear now."),
  ])
  func saysThatOrdinaryWordsWillChange(heard: String, right: String, transcript: String) async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix(heard, in: transcript, bench))
    #expect(fix.changesOrdinaryWords == nil)
    fix.right = " \(right)"
    await fix.check()
    #expect(fix.changesOrdinaryWords == right)
    #expect(bench.store.words.isEmpty)
    #expect(await fix.save() == right)
    #expect(bench.store.words.map(\.entry) == [.init(term: right, soundsLike: [heard])])
    #expect(
      try await bench.dictate(transcript) == transcript.replacingOccurrences(of: heard, with: right))
  }

  /// English words in a Polish sentence are the term already, and an English sentence keeps them.
  @Test func addsTheWordAloneWhenThatAlreadyWritesTheWords() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("use state", in: "Przenieś ten filtr do use state i sprawdź.", bench))
    fix.right = "useState"
    await fix.check()
    #expect(fix.changesOrdinaryWords == nil)
    #expect(await fix.save() == "useState")
    #expect(bench.store.words.map(\.entry) == [.init(term: "useState")])
    #expect(try await bench.dictate("Przenieś to do use state.") == "Przenieś to do useState.")
    #expect(try await bench.dictate("We use state funds.") == "We use state funds.")
  }

  @Test(arguments: [("wersela", "Vercela"), ("werselu", "Vercelu")])
  func addsTheWordAloneWhenThatAlreadyKeepsTheEnding(heard: String, written: String) async throws {
    let bench = try await bench([.init(term: "Mm", soundsLike: [heard])])
    defer { bench.remove() }
    let transcript = "Nie ma \(heard) dzisiaj."
    let fix = try #require(fix(heard, in: transcript, bench))
    fix.right = "Vercel"
    #expect(await fix.save() == "Vercel")
    #expect(bench.store.words.map(\.entry) == [.init(term: "Mm"), .init(term: "Vercel")])
    #expect(try await bench.dictate(transcript) == "Nie ma \(written) dzisiaj.")
  }

  @Test func aTaughtWordAlreadyWritesItsEndings() async throws {
    let entry = Vocabulary.Entry(term: "Cursor", soundsLike: ["kursor"])
    let bench = try await bench([entry])
    defer { bench.remove() }
    let transcript = "Nie ma kursora dzisiaj."
    let fix = try #require(fix("kursora", in: transcript, bench))
    fix.right = "cursor"
    await fix.check()
    #expect(fix.changesOrdinaryWords == nil)
    #expect(await fix.save() == "Cursor")
    #expect(bench.store.words.map(\.entry) == [entry])
    #expect(try await bench.dictate(transcript) == "Nie ma Cursora dzisiaj.")
  }

  /// In every alphabetical order of the two words.
  @Test(arguments: [["Wersel", "x y z"], ["wer sel", "x y z"]], ["Aa", "Bb", "Yy", "Zz"])
  func movesASpellingToTheLatestWord(spellings: [String], right: String) async throws {
    let bench = try await bench([
      .init(term: "Bb"), .init(term: "Mm", soundsLike: spellings), .init(term: "Yy"),
    ])
    defer { bench.remove() }
    let fix = try #require(fix("wersel", bench))
    fix.right = right
    #expect(await fix.save() == right)
    #expect(fix.owner == nil)
    #expect(bench.store.word(named: "Mm")?.soundsLike == ["x y z"])
    #expect(bench.store.word(named: right)?.soundsLike == ["wersel"])
    #expect(try await bench.dictate("na wersel") == "na \(right)")
  }

  @Test(arguments: ["Aa", "Bb", "Yy", "Zz"])
  func saysWhenWhatWasHeardIsAnotherWord(right: String) async throws {
    let entries = [Vocabulary.Entry(term: "Bb"), .init(term: "Wersel"), .init(term: "Yy")]
    let bench = try await bench(entries)
    defer { bench.remove() }
    let fix = try #require(fix("wersel", bench))
    #expect(fix.owner == nil)
    fix.right = right
    #expect(await fix.save() == nil)
    #expect(fix.owner == "Wersel")
    #expect(fix.changesOrdinaryWords == nil)
    #expect(bench.store.words.map(\.entry) == entries)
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
