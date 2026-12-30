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
    #expect(!fix.isOrdinary)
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

  @Test func showsTheChoiceForAnOrdinaryWordBeforeItSaves() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("kursor", bench))
    fix.right = "Cursor"
    #expect(await fix.save() == nil)
    #expect(fix.isOrdinary)
    #expect(fix.always)
    #expect(bench.store.words.isEmpty)
    #expect(await fix.save() == "Cursor")
    #expect(
      bench.store.words.map(\.entry) == [.init(term: "Cursor", soundsLike: ["kursor"], always: ["kursor"])])
    #expect(try await bench.dictate("otwórz kursor") == "otwórz Cursor")
  }

  /// The page, Fix and a dictation agree on which words are ordinary.
  @Test(arguments: [
    ("kursor", "Cursor", "Otwórz kursor."), ("To nie", "Tony", "Mamy plan. To nie jest dobry pomysł."),
  ])
  func addsTheWordAloneWhenTheChoiceIsOff(heard: String, right: String, transcript: String) async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix(heard, in: transcript, bench))
    fix.right = right
    await fix.check()
    #expect(fix.isOrdinary)
    fix.always = false
    #expect(await fix.save() == right)
    #expect(bench.store.words.map(\.entry) == [.init(term: right)])

    let id = try bench.id(right)
    bench.store.addSpelling(heard, to: id)
    #expect(await bench.store.ordinaryForms(of: try #require(bench.store.words.first)).contains(heard))
    #expect(try await bench.dictate(transcript) == transcript)
    bench.store.setAlways(true, heard, for: id)
    #expect(
      try await bench.dictate(transcript) == transcript.replacingOccurrences(of: heard, with: right))
  }

  /// English words in a Polish sentence are the term, and an English sentence keeps them.
  @Test(arguments: [
    ("Przenieś ten filtr do use state i sprawdź.", false), ("We use state funds.", true),
    ("Przenieś to do use state. We use state funds.", false),
    ("We use state funds. Przenieś to do use state.", true),
  ])
  func judgesTheWordsInTheirSentence(transcript: String, isOrdinary: Bool) async throws {
    let bench = try await bench()
    defer { bench.remove() }
    let fix = try #require(fix("use state", in: transcript, bench))
    fix.right = "useState"
    await fix.check()
    #expect(fix.isOrdinary == isOrdinary)
    #expect(await fix.save() == "useState")
    #expect(
      bench.store.words.map(\.entry)
        == [.init(term: "useState", soundsLike: ["use state"], always: isOrdinary ? ["use state"] : [])])
    #expect(try await bench.dictate("Przenieś to do use state.") == "Przenieś to do useState.")
    let english = try await bench.dictate("We use state funds.")
    #expect(english == (isOrdinary ? "We useState funds." : "We use state funds."))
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

  @Test func changesOnlyTheWordsThatWereHeard() async throws {
    let bench = try await bench()
    defer { bench.remove() }
    for (heard, right) in [("kursor", "Cursor"), ("line ear", "Linear")] {
      let fix = try #require(fix(heard, in: "Open \(heard) now.", bench))
      fix.right = right
      await fix.check()
      #expect(fix.isOrdinary)
      #expect(await fix.save() == right)
      #expect(try await bench.dictate("Open \(heard) now.") == "Open \(right) now.")
    }
    for text in ["Please move the cursor to the left.", "It has a linear scale."] {
      #expect(try await bench.dictate(text) == text)
    }
  }

  @Test func takesTheSpellingFromAnotherWordWhenTheChoiceIsOff() async throws {
    let bench = try await bench([
      .init(term: "Kurs", soundsLike: ["kursor"]), .init(term: "Cursor", soundsLike: ["kerser"]),
    ])
    defer { bench.remove() }
    let fix = try #require(fix("kursor", bench))
    fix.right = "Cursor"
    await fix.check()
    #expect(fix.isOrdinary)
    fix.always = false
    #expect(await fix.save() == "Cursor")
    #expect(
      bench.store.words.map(\.entry) == [.init(term: "Cursor", soundsLike: ["kerser"]), .init(term: "Kurs")])
  }

  /// `use state` works in a Polish sentence, so turning it down in an English one must not take it away.
  @Test func keepsTheWordsOwnSpellingWhenTheChoiceIsOff() async throws {
    let entry = Vocabulary.Entry(term: "useState", soundsLike: ["use state"])
    let bench = try await bench([entry])
    defer { bench.remove() }
    let fix = try #require(fix("use state", in: "We use state funds.", bench))
    fix.right = "useState"
    await fix.check()
    #expect(fix.isOrdinary)
    fix.always = false
    #expect(await fix.save() == "useState")
    #expect(bench.store.words.map(\.entry) == [entry])
  }

  @Test func keepsTheEndingOfAnOrdinaryWordThatAlwaysChanges() async throws {
    let bench = try await bench([.init(term: "Codex", soundsLike: ["kodeks"])])
    defer { bench.remove() }
    let transcript = "Napisz to w kodeksie."
    let fix = try #require(fix("kodeksie", in: transcript, bench))
    fix.right = "Codex"
    await fix.check()
    #expect(await fix.save() == "Codex")
    #expect(
      bench.store.words.map(\.entry) == [.init(term: "Codex", soundsLike: ["kodeks"], always: ["kodeks"])])
    #expect(try await bench.dictate(transcript) == "Napisz to w Codexie.")
  }

  @Test func offersNothingForAWordThatAlwaysChanges() async throws {
    let bench = try await bench([.init(term: "Cursor", soundsLike: ["kursor"], always: ["kursor"])])
    defer { bench.remove() }
    let fix = try #require(fix("kursor", bench))
    fix.right = "cursor"
    await fix.check()
    #expect(!fix.isOrdinary)
    #expect(await fix.save() == "Cursor")
    #expect(
      bench.store.words.map(\.entry) == [.init(term: "Cursor", soundsLike: ["kursor"], always: ["kursor"])])
  }

  @Test func offersNothingForAnEndingOfAWordThatAlwaysChanges() async throws {
    let entry = Vocabulary.Entry(term: "Cursor", soundsLike: ["kursor"], always: ["kursor"])
    let bench = try await bench([entry])
    defer { bench.remove() }
    let transcript = "Nie ma kursora dzisiaj."
    #expect(try await bench.dictate(transcript) == "Nie ma Cursora dzisiaj.")
    let fix = try #require(fix("kursora", in: transcript, bench))
    fix.right = "Cursor"
    await fix.check()
    #expect(!fix.isOrdinary)
    #expect(await fix.save() == "Cursor")
    #expect(bench.store.words.map(\.entry) == [entry])
    #expect(try await bench.dictate(transcript) == "Nie ma Cursora dzisiaj.")
  }

  @Test func showsTheChoiceForAnEndingOfAnOrdinaryWordThatWasNotTaught() async throws {
    let bench = try await bench([.init(term: "Cursor")])
    defer { bench.remove() }
    let fix = try #require(fix("kursora", in: "Nie ma kursora dzisiaj.", bench))
    fix.right = "Cursor"
    await fix.check()
    #expect(fix.isOrdinary)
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
    #expect(!fix.isOrdinary)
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
