import AppKit
import DictationCore
import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

@Suite struct VocabularyStepTests {
  private let vocabulary = Vocabulary(entries: [.init(term: "Vercel", wrongSpellings: ["wersel"])])

  @Test func correctsATranscript() async throws {
    let step = VocabularyStep(dictionary: FakeDictionary(misheard: ["wersel"]), limit: .seconds(60))
    await step.use(vocabulary)
    let transcript = try #require(Transcript("Wrzuć to na wersel."))
    #expect(await step.processor.process(transcript).text == "Wrzuć to na Vercel.")
  }

  @Test func leavesTheTranscriptAloneWithoutAVocabulary() async throws {
    let step = VocabularyStep(dictionary: FakeDictionary(misheard: ["wersel"]))
    let transcript = try #require(Transcript("Wrzuć to na wersel."))
    #expect(await step.processor.process(transcript) == transcript)
  }

  @Test func asksNoDictionaryWithoutAVocabulary() async {
    await confirmation(expectedCount: 0) { asked in
      let step = VocabularyStep(dictionary: WatchedDictionary { asked() })
      await step.use(Vocabulary())
      _ = await step.corrected("Wrzuć to na wersel.")
    }
  }
}

private struct WatchedDictionary: WordDictionary {
  let asked: @Sendable () -> Void

  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion> {
    asked()
    return questions
  }
}

/// Answers long after a dictation should be pasted.
private struct SlowDictionary: WordDictionary {
  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion> {
    if questions.contains(WordQuestion("vercel0")) { try? await Task.sleep(for: .seconds(5)) }
    return []
  }
}

@Suite struct VocabularyStepLimitTests {
  private func correct(
    _ text: String, asking dictionary: any WordDictionary, terms: Int = 1
  ) async -> (String, Duration) {
    let step = VocabularyStep(dictionary: dictionary)
    await step.use(
      Vocabulary(entries: (0..<terms).map { .init(term: "Vercel\($0)", wrongSpellings: ["wersel"]) }))
    var corrected = ""
    let time = await ContinuousClock().measure { corrected = await step.corrected(text) }
    return (corrected, time)
  }

  @Test func returnsTheTextWhenTheDictionaryIsSlow() async {
    let (text, time) = await correct("na vercel0", asking: SlowDictionary())
    #expect(text == "na vercel0")
    #expect(time < .seconds(2))
  }

  @Test func returnsTheTextWhenMatchingIsSlow() async {
    let long = (0..<2000).map { "wersel\($0)" }.joined(separator: " ")
    let (text, time) = await correct(long, asking: FakeDictionary(), terms: 2000)
    #expect(text == long)
    #expect(time < .seconds(2))
  }
}

@Suite struct VocabularyFileTests {
  private let folder = temporaryFolder()

  private func write(_ json: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(json.utf8).write(to: folder.appending(path: "vocabulary.json"))
  }

  @Test func anAbsentFileIsAnEmptyVocabulary() throws {
    #expect(try VocabularyFile(folder: folder).load() == Vocabulary())
  }

  @Test func readsBackWhatItSaved() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = VocabularyFile(folder: folder)
    let vocabulary = Vocabulary(entries: [
      .init(term: "Cursor", wrongSpellings: ["kursor"]), .init(term: "Żabka"),
    ])
    try file.save(vocabulary)
    #expect(try file.load() == vocabulary)
  }

  @Test func aTermAloneIsEnough() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(#"{"version": 1, "vocabulary": {"entries": [{"term": "BLIK"}]}}"#)
    #expect(try VocabularyFile(folder: folder).load() == Vocabulary(entries: [.init(term: "BLIK")]))
  }

  @Test func keepsTheKeysOfAFileThatExists() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let json = """
      {
        "version" : 1,
        "vocabulary" : {
          "entries" : [
            {
              "soundsLike" : [
                "kursor"
              ],
              "term" : "Cursor"
            }
          ]
        }
      }
      """
    try write(json)
    let file = VocabularyFile(folder: folder)
    let vocabulary = try file.load()
    #expect(vocabulary == Vocabulary(entries: [.init(term: "Cursor", wrongSpellings: ["kursor"])]))
    try file.save(vocabulary)
    #expect(try String(contentsOf: file.url, encoding: .utf8) == json)
  }

  @Test func keepsTheMarkOfAWordThatMayHaveAnEnding() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = VocabularyFile(folder: folder)
    let vocabulary = Vocabulary(entries: [.init(term: "Zustanda", mayHaveEnding: true), .init(term: "BLIK")])
    try file.save(vocabulary)
    #expect(try file.load() == vocabulary)
    #expect(try String(contentsOf: file.url, encoding: .utf8).split(separator: "mayHaveEnding").count == 2)
  }

  @Test func ignoresAKeyItDoesNotKnow() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(
      #"{"version": 1, "vocabulary": {"entries": [{"term": "Cursor", "soundsLike": ["kursor"], "always": ["cursor"]}]}}"#
    )
    #expect(
      try VocabularyFile(folder: folder).load()
        == Vocabulary(entries: [.init(term: "Cursor", wrongSpellings: ["kursor"])]))
  }

  @Test(arguments: [
    "not json", "{}", #"{"version": 1}"#, #"{"version": 1, "vocabulary": {"entries": [{}]}}"#,
  ])
  func refusesADamagedFile(contents: String) throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(contents)
    #expect(throws: VocabularyFile.ReadError.damaged) { try VocabularyFile(folder: folder).load() }
  }

  @Test func refusesAFileFromALaterVersion() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try write(#"{"version": 2, "terms": []}"#)
    #expect(throws: VocabularyFile.ReadError.unknownVersion(2)) { try VocabularyFile(folder: folder).load() }
  }
}

/// macOS's dictionaries without the hurry of a dictation, for a busy CI machine.
private struct PatientDictionary: WordDictionary {
  private let dictionary = SystemDictionary()

  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion> {
    await dictionary.ordinary(among: questions, in: text, patience: .seconds(60))
  }
}

/// macOS can list a language and still accept every word in it.
private let hasPolishDictionary =
  NSSpellChecker.shared.checkSpelling(
    of: "wersel", startingAt: 0, language: "pl", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
  ).location != NSNotFound

/// These ask macOS's own dictionaries.
@Suite(.enabled(if: hasPolishDictionary, "needs the Polish dictionary"))
struct SystemDictionaryTests {
  private let patience = Duration.milliseconds(60)

  @Test func knowsPolishAndEnglishWordsInOneText() async {
    let dictionary = SystemDictionary()
    let words = Set(["drzewo", "colour", "color", "wersel"].map { WordQuestion($0) })
    _ = await dictionary.ordinary(among: words, in: "drzewo", patience: patience)
    // The first answers may come after the wait, so this asks again until they are kept.
    // A busy CI machine needs seconds for the first one.
    var ordinary = words
    let end = ContinuousClock.now + .seconds(60)
    while ordinary.contains(WordQuestion("wersel")), ContinuousClock.now < end {
      try? await Task.sleep(for: .milliseconds(50))
      ordinary = await dictionary.ordinary(among: words, in: "drzewo", patience: patience)
    }
    #expect(Set(ordinary.map(\.word)) == ["drzewo", "colour", "color"])
  }

  @Test func doesNotWaitForABusyMainActor() async {
    let dictionary = SystemDictionary()
    let (started, start) = AsyncStream<Void>.makeStream()
    let busy = Task { @MainActor in
      start.finish()
      blockThread(seconds: 0.5)
    }
    for await _ in started {}
    var ordinary: Set<WordQuestion> = []
    let wait = await ContinuousClock().measure {
      ordinary = await dictionary.ordinary(among: [WordQuestion("wersel")], in: "wersel", patience: patience)
    }
    #expect(ordinary == [WordQuestion("wersel")])
    #expect(wait < .milliseconds(400))
    await busy.value
  }

  private func dictate(_ text: String, with vocabulary: Vocabulary) async -> String {
    let step = VocabularyStep(dictionary: PatientDictionary(), limit: .seconds(60))
    await step.use(vocabulary)
    return await step.corrected(text)
  }

  /// In every language of a dictation, whatever the sentence around it is.
  @Test(arguments: [
    ("Ale to nie działa.", "Ale Tony działa."), ("They said to nie again.", "They said Tony again."),
    ("Otwórz to w cloud code dzisiaj.", "Otwórz to w Claude Code dzisiaj."),
    ("We keep the cloud code here.", "We keep the Claude Code here."),
  ])
  func alwaysReplacesAWrongSpelling(heard: String, written: String) async {
    let vocabulary = Vocabulary(entries: [
      .init(term: "Tony", wrongSpellings: ["to nie"]),
      .init(term: "Claude Code", wrongSpellings: ["cloud code"]),
    ])
    #expect(await dictate(heard, with: vocabulary) == written)
  }

  @Test(arguments: [
    ("co worker", "Coworkr", "Ask the co worker for the answer."),
    ("mi drone", "Midrone", "Fly the mi drone over the field."),
    ("w get", "wget", "Run w get on the server."), ("w get", "wget", "Pobierz ten plik przez w get."),
  ])
  @MainActor func aFixChangesTheNextDictation(heard: String, right: String, transcript: String) async throws {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = VocabularyStore(
      file: VocabularyFile(folder: folder),
      step: VocabularyStep(dictionary: PatientDictionary(), limit: .seconds(60)))
    await store.load()
    let range = (transcript as NSString).range(of: heard)
    let fix = try #require(VocabularyFix(range, in: transcript, for: store))
    fix.right = right
    await fix.check()
    #expect(await fix.save() == right)
    await store.finish()
    let next = await store.processor.process(try #require(Transcript(transcript))).text
    #expect(next == transcript.replacingOccurrences(of: heard, with: right))
  }

  /// Terms that have no wrong spellings.
  private static let own = Vocabulary(
    entries: ["ChangeSet", "Turborepo", "DatabaseSync", "SuperSprawa"].map { .init(term: $0) })

  /// The Polish dictionary has many English words, such as "change", "turbo" and "Database".
  @Test(arguments: [
    ("Klient dostaje nowy change set z bazy.", "Klient dostaje nowy ChangeSet z bazy."),
    ("Dodaj pakiet do Turbo Repo.", "Dodaj pakiet do Turborepo."),
    ("Dodaj pakiet do turbo repo.", "Dodaj pakiet do Turborepo."),
    ("To moduł, który używa Database Sync.", "To moduł, który używa DatabaseSync."),
    ("To była super sprawa.", "To była super sprawa."),
    ("Super sprawa, dodaj to jeszcze dzisiaj.", "Super sprawa, dodaj to jeszcze dzisiaj."),
  ])
  func joinsTheTermsOwnWordsUnlessTheyAreOnlyPolish(heard: String, written: String) async {
    #expect(await dictate(heard, with: Self.own) == written)
  }

  private static let names = Vocabulary(entries: [
    .init(term: "Jagielski", wrongSpellings: ["Jagelski"]),
    .init(term: "Jakuszyce", wrongSpellings: ["Jakuszice"]),
    .init(term: "Nice", wrongSpellings: ["nice"]), .init(term: "Ikea", wrongSpellings: ["Ikkea"]),
    .init(term: "Netlify", wrongSpellings: ["netlifaj"]), .init(term: "deploy", wrongSpellings: ["diploj"]),
    .init(term: "device", wrongSpellings: ["dewajs"]), .init(term: "Eunice"),
    .init(term: "Pulaski"), .init(term: "Da Nice"), .init(term: "Polański", wrongSpellings: ["polski"]),
  ])

  @Test(arguments: [
    ("Zapytaj pana Jagelskiego o fakturę.", "Zapytaj pana Jagielskiego o fakturę."),
    ("Daj to panu Jagelskiemu jutro.", "Daj to panu Jagielskiemu jutro."),
    ("Rozmawiam z panem Jagelskim o fakturze.", "Rozmawiam z panem Jagielskim o fakturze."),
    ("Jadę do państwa Jagelskich jutro.", "Jadę do państwa Jagielskich jutro."),
    ("Jadę z państwem Jagelskimi jutro.", "Jadę z państwem Jagielskimi jutro."),
    ("Mówię o Jagiel skim jutro.", "Mówię o Jagielskim jutro."),
    ("Byłem w Jakuszicach w zimie.", "Byłem w Jakuszycach w zimie."),
    ("Jadę do Jakuszic jutro.", "Jadę do Jakuszyc jutro."),
    ("Jadę do Jaku szyc jutro.", "Jadę do Jakuszyc jutro."),
    ("Jadę do ikei po szafę.", "Jadę do Ikei po szafę."), ("Jadę do Ikkei jutro.", "Jadę do Ikei jutro."),
    ("Nie mam netlifaju w domu.", "Nie mam Netlify'u w domu."),
    ("Wrzuć to do netlify'a teraz.", "Wrzuć to do Netlify'a teraz."),
    ("Jest już po diploju.", "Jest już po deployu."),
    ("Mówię o dewajsach jutro.", "Mówię o device'ach jutro."),
  ])
  func keepsTheEndingOfAName(heard: String, written: String) async {
    #expect(await dictate(heard, with: Self.names) == written)
  }

  @Test(arguments: [
    "Przepisy EU nic.", "Mr EU nic.", "The Pula skim milk", "To nie da nic dobrego.", "Już nic nie mam.",
    "Uczę się polskiego od roku.", "We work with EUNIC in Brussels.",
  ])
  func replacesNoOrdinaryWordsWithAnotherFormOfAName(_ text: String) async {
    #expect(await dictate(text, with: Self.names) == text)
  }

  @Test(arguments: [
    ("Połącz się przez tail scale'a teraz.", "Połącz się przez Tailscale'a teraz."),
    ("Our Tail Scales are broken.", "Our Tailscales are broken."),
    ("Dane są w fire basie od wczoraj.", "Dane są w Firebase'ie od wczoraj."),
    ("Wyślij to na snap chata teraz.", "Wyślij to na Snapchata teraz."),
    ("I lost my Air Pods today.", "I lost my Airpods today."),
  ])
  func joinsATermHeardAsOrdinaryWordsWithAnEnding(heard: String, written: String) async {
    let products = Vocabulary(
      entries: ["Tailscale", "Firebase", "Snapchat", "Airpod"].map { .init(term: $0) })
    #expect(await dictate(heard, with: products) == written)
  }

  @Test(arguments: [
    (["OS"], "Our OSS license is MIT."), (["OS", "OSS"], "Our OSS license is MIT."),
    (["JS", "JSS"], "We use JSS here."), (["IS", "ISS"], "The ISS is in orbit."),
    (["Straus", "Strauss"], "We listened to Strauss."), (["Klos"], "Kapitan Kloss wrócił."),
    (["Hugo Bos"], "We use Hugo Boss here."),
  ])
  func leavesADoubledLastLetterOfAnotherNameAlone(terms: [String], text: String) async {
    #expect(await dictate(text, with: Vocabulary(entries: terms.map { .init(term: $0) })) == text)
  }

  @Test func leavesTheTermsOwnWordsAloneWithoutAnAnswer() async {
    let text = "Dodaj pakiet do turbo repo."
    let correction = VocabularyIndex(Self.own).correction(of: text)
    let ordinary = await SystemDictionary().ordinary(
      among: correction.questions, in: text, patience: .zero)
    #expect(ordinary == correction.questions)
    #expect(correction.text(ordinary: ordinary) == text)
  }

  private func blockThread(seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

  private static let installed: Set<String> = [
    "ar", "ars", "de", "en", "en_GB", "nb", "nn", "pl", "pt_BR", "pt_PT",
  ]

  @Test(arguments: [
    ("pt", ["pt_BR", "pt_PT"]), ("de", ["de"]), ("ar", ["ar"]), ("nb", ["nb"]),
    ("zh-Hans", []), ("ja", []),
  ])
  func findsTheDictionariesOfALanguage(language: String, dictionaries: [String]) {
    #expect(SystemDictionary.dictionaries(for: [language], among: Self.installed) == dictionaries)
  }

  @Test(
    .enabled(if: NSSpellChecker.shared.availableLanguages.contains { $0.hasPrefix("pt") }),
    arguments: [
      ("Precisamos colocar isso no wersel ainda hoje.", "Precisamos colocar isso no Vercel ainda hoje."),
      ("O repositório já está no github desde ontem.", "O repositório já está no GitHub desde ontem."),
      ("Precisamos falar sobre isso ainda hoje.", "Precisamos falar sobre isso ainda hoje."),
      // Only the Portuguese dictionary knows that "redes" is a word and not Redis.
      ("As redes sociais mudaram tudo no trabalho.", "As redes sociais mudaram tudo no trabalho."),
    ])
  func correctsPortuguese(heard: String, written: String) async {
    let vocabulary = Vocabulary(entries: [
      .init(term: "Vercel"), .init(term: "GitHub"), .init(term: "Redis"),
    ])
    #expect(await dictate(heard, with: vocabulary) == written)
  }

  @Test func countsEveryWordAsOrdinaryInALanguageWithoutADictionary() async {
    let text = "今日は新しい本を買いました 明日は 友達と 映画を 見ます"
    #expect(
      await PatientDictionary().ordinary(among: [WordQuestion("wersel")], in: text, patience: patience)
        == [WordQuestion("wersel")])
  }
}
