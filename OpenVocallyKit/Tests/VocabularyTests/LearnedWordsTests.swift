import Foundation
import Testing
import VocabularyCore

@testable import Vocabulary

/// Knows `polish` and `english` words, each in the case given, and no others.
private struct TwoLanguages: WordDictionary {
  var polish: Set<String> = []
  var english: Set<String> = []

  func ordinary(
    among questions: Set<WordQuestion>, in text: String, patience: Duration
  ) async -> Set<WordQuestion> {
    questions.filter {
      switch $0.language {
      case .any: polish.contains($0.word) || english.contains($0.word)
      case .polish: polish.contains($0.word)
      case .notEnglish: !english.contains($0.word)
      }
    }
  }
}

@MainActor private func withStore(
  _ dictionary: some WordDictionary, _ entries: [Vocabulary.Entry] = [],
  _ body: (VocabularyStore) async throws -> Void
) async throws {
  let folder = temporaryFolder()
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = VocabularyStore(
    file: VocabularyFile(folder: folder), step: VocabularyStep(dictionary: dictionary, limit: .seconds(60)))
  await store.load()
  for entry in entries { store.add(entry.term, wrongSpellings: entry.wrongSpellings) }
  try await body(store)
  await store.finish()
}

@MainActor @Suite struct CorrectionSaveTests {
  /// Saves `heard` in "Mamy to w … od dawna." and returns the word's wrong spellings.
  private func save(
    _ heard: String, as term: String, written: String, knowing dictionary: TwoLanguages = .init()
  ) async throws -> [String]? {
    var spellings: [String]?
    try await withStore(dictionary) { store in
      let text = "Mamy to w \(heard) od dawna."
      let range = try #require(text.range(of: heard))
      #expect(await store.save(range, in: text, as: term, written: written) == term)
      spellings = store.word(named: term)?.wrongSpellings
      await store.finish()
      #expect(
        await store.processor.process(try #require(.init(text))).text == "Mamy to w \(written) od dawna.")
    }
    return spellings
  }

  @Test func listsNothingWhenTheWordAloneWritesTheCorrection() async throws {
    #expect(try await save("werselu", as: "Vercel", written: "Vercelu") == [])
  }

  @Test(arguments: [
    ("kobernajsie", "Kubernetes", "Kubernetesie", "kobernajs"), ("wygmie", "Figma", "Figmie", "wygma"),
    ("strajpa", "Stripe", "Stripe'a", "strajp"),
  ])
  func listsWhatWasHeardWithoutTheSharedEnding(
    heard: String, term: String, written: String, spelling: String
  ) async throws {
    #expect(try await save(heard, as: term, written: written) == [spelling])
  }

  /// "kurs" listed for Codex would change every course.
  @Test func neverListsAnOrdinaryWordForItsEnding() async throws {
    try await withStore(TwoLanguages(polish: ["kurs"])) { store in
      let text = "Mamy to w kursu od dawna."
      let range = try #require(text.range(of: "kursu"))
      await store.save(range, in: text, as: "Codex", written: "Codexu")
      #expect(store.word(named: "Codex")?.wrongSpellings == ["kursu"])
    }
  }

  @Test(arguments: [
    Vocabulary.Entry(term: "Strajp"), .init(term: "Strike", wrongSpellings: ["strajp"]),
  ])
  func leavesAnotherWordItsSpelling(other: Vocabulary.Entry) async throws {
    try await withStore(TwoLanguages(), [other]) { store in
      let text = "Mamy to w strajpa od dawna."
      let range = try #require(text.range(of: "strajpa"))
      await store.save(range, in: text, as: "Stripe", written: "Stripe'a")
      #expect(store.words.map(\.entry).contains(other))
      #expect(store.word(named: "Stripe")?.wrongSpellings == ["strajpa"])
    }
  }

  @Test func savesNothingWhenWhatWasHeardIsAnotherWord() async throws {
    try await withStore(TwoLanguages(), [.init(term: "Wersel")]) { store in
      let text = "Mamy wersel."
      let range = try #require(text.range(of: "wersel"))
      #expect(await store.save(range, in: text, as: "Vercel", written: "Vercel") == nil)
      #expect(store.words.map(\.term) == ["Wersel"])
    }
  }
}

#if FEATURE_LEARN_FROM_EDITS
  @MainActor @Suite struct LearnedWordsTests {
    private let dictionary = TwoLanguages(
      polish: [
        "kod", "kursor", "jest", "Gdańsk", "Gdańska", "to", "już", "efekt", "super", "baza", "Zamówienie",
        "zamówienie", "Nowak",
      ],
      english: ["Vercel", "GitHub", "super", "base", "react", "React", "cloud", "Claude", "code"])

    /// The offers, as "heard > term", for a field that is the paste alone unless it has `before`.
    private func offers(
      _ pasted: String, _ edited: String, before: String = "", knowing entries: [Vocabulary.Entry] = []
    ) async throws -> [String] {
      var offers: [String] = []
      try await withStore(dictionary, entries) { store in
        let field = before + pasted
        let paste = field.index(field.startIndex, offsetBy: before.count)..<field.endIndex
        offers = await store.learnedWords(field: field, paste: paste, edited: edited)
          .map { "\(field[$0.range]) > \($0.term)" }
      }
      return offers
    }

    @Test(arguments: [
      ("Wrzuć to na wersela.", "Wrzuć to na Vercela.", ["wersela > Vercel"]),
      ("Zadzwoń do pana Jagelskiego.", "Zadzwoń do pana Jagielskiego.", ["Jagelskiego > Jagielski"]),
      ("Rozmawiam z panią Wiśnieską.", "Rozmawiam z panią Wiśniewską.", ["Wiśnieską > Wiśniewska"]),
      ("Podłącz to do super bejsa.", "Podłącz to do Supabase'a.", ["super bejsa > Supabase"]),
      ("We keep it in super base now.", "We keep it in Supabase now.", ["super base > Supabase"]),
      ("Backend zwraca dżej dablju ti.", "Backend zwraca JWT.", ["dżej dablju ti > JWT"]),
      ("Look at Nuwen's slides.", "Look at Nguyen's slides.", ["Nuwen > Nguyen"]),
      (
        "The grafauna and promethius alerts.", "The Grafana and Prometheus alerts.",
        ["grafauna > Grafana", "promethius > Prometheus"]
      ),
    ])
    func offersTheMisheardWord(pasted: String, edited: String, expected: [String]) async throws {
      #expect(try await offers(pasted, edited) == expected)
    }

    @Test func offersTheWordAsWrittenWhenItsBaseFormIsUncertain() async throws {
      #expect(
        try await offers("Jestem na obiedzie w Suałkach.", "Jestem na obiedzie w Suwałkach.")
          == ["Suałkach > Suwałkach"])
    }

    @Test(arguments: [
      ("Otwórz kursor teraz.", "Otwórz Cursor teraz."),
      ("I asked cloud code about it.", "I asked Claude Code about it."),
      ("Popraw to już efekt jest.", "Popraw useEffect jest."),
      ("Wracam z Gdańsk jutro.", "Wracam z Gdańska jutro."),
      ("Trzymamy to w Zustand dzisiaj.", "Trzymamy to w Zustandzie dzisiaj."),
      ("Testy są w Playwright od dawna.", "Testy są w Playwrighcie od dawna."),
      ("Mam rozmowę z Zalando jutro.", "Mam rozmowę z Zalandem jutro."),
      ("Zamuwienie dotarło.", "Zamówienie dotarło."),
      ("We track it in zustand now.", "We track it in Zustand now."),
      ("Zrób mergowy call teraz.", "Zrób Mergowy Call teraz."),
      ("Ask gpt4 about it.", "Ask GPT5 about it."),
      ("Używam Qwen na co dzień.", "Używam Qwen3 na co dzień."),
      ("Odpal userlist jeszcze raz.", "Odpal UserList2 jeszcze raz."),
      ("Mamy to w Supabase'em od dawna.", "Mamy to w Supabasem od dawna."),
      ("Nie ma tego w Gradle'a od dawna.", "Nie ma tego w Gradla od dawna."),
      ("Mamy to w Airtablu od dawna.", "Mamy to w Airtable\u{2019}u od dawna."),
      ("Send it with Mailgun today.", "Send it with Postmark today."),
      ("Otwórz src/wersel teraz.", "Otwórz src/Vercel teraz."),
      ("Zróbmy to na wersel.", "Plan jest inny, więc jutro wszyscy wrzucamy poprawki na Vercel."),
    ])
    func staysSilentWhenNothingWasMisheard(pasted: String, edited: String) async throws {
      #expect(try await offers(pasted, edited) == [])
    }

    @Test func staysSilentOutsideThePaste() async throws {
      #expect(
        try await offers("Gotowe.", "Wersja na Vercel. Gotowe.", before: "Wersja na wersel. ") == [])
    }

    @Test(arguments: [
      Vocabulary.Entry(term: "Vercel"), .init(term: "Vercel", wrongSpellings: ["wersel"]),
      .init(term: "Wersel"),
    ])
    func staysSilentWhenTheVocabularyHasTheWords(entry: Vocabulary.Entry) async throws {
      #expect(
        try await offers("Wrzuć to na wersel.", "Wrzuć to na Vercel.", knowing: [entry]) == [])
    }
  }

  /// Which words are ordinary is for macOS's own dictionaries to say here.
  @MainActor @Suite(.enabled(if: hasPolishDictionary, "needs the Polish dictionary"))
  struct LearnedOrdinaryWordsTests {
    private func terms(_ pasted: String, _ edited: String) async throws -> [String] {
      var terms: [String] = []
      try await withStore(PatientDictionary()) { store in
        terms = await store.learnedWords(
          field: pasted, paste: pasted.startIndex..<pasted.endIndex, edited: edited
        ).map(\.term)
      }
      return terms
    }

    @Test(arguments: [
      ("Pismo do pana prezydęta jest gotowe.", "Pismo do Pana Prezydenta jest gotowe."),
      ("Wyślij to do klięta jeszcze dzisiaj.", "Wyślij to do Klienta jeszcze dzisiaj."),
      ("Wyślemy to w paździeniku do klienta.", "Wyślemy to w Październiku do klienta."),
      ("Spotkajmy się w poniedziałeg po południu.", "Spotkajmy się w Poniedziałek po południu."),
      ("Please ask the presydent about it.", "Please ask the President about it."),
      // No small word shows the language.
      ("Witam serdecznie panie kierownyku", "Witam serdecznie Panie Kierowniku"),
      (
        "Is it in the docs and the review? Zapytaj o to pana prezydęta.",
        "Is it in the docs and the review? Zapytaj o to Pana Prezydenta."
      ),
    ])
    func staysSilentForAnOrdinaryWordWithACapital(pasted: String, edited: String) async throws {
      #expect(try await terms(pasted, edited) == [])
    }

    @Test(arguments: [
      ("Zapisz to w noszyn od razu.", "Zapisz to w Notion od razu.", "Notion"),
      ("I bought it at Jabka and it is great.", "I bought it at Żabka and it is great.", "Żabka"),
    ])
    func offersANameThatIsAWordOfTheOtherLanguage(
      pasted: String, edited: String, term: String
    ) async throws {
      #expect(try await terms(pasted, edited) == [term])
    }
  }
#endif
