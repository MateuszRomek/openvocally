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
  _ dictionary: any WordDictionary, _ entries: [Vocabulary.Entry] = [],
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

  /// "kurs" listed for Codex would change every course, and "kursu" would lose its ending.
  @Test func neverListsAnOrdinaryWordForItsEnding() async throws {
    try await withStore(TwoLanguages(polish: ["kurs"])) { store in
      let text = "Mamy to w kursu od dawna."
      let range = try #require(text.range(of: "kursu"))
      await store.save(range, in: text, as: "Codex", written: "Codexu")
      #expect(store.word(named: "Codex")?.wrongSpellings == [])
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
      #expect(store.word(named: "Stripe")?.wrongSpellings == [])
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
  /// With the macOS dictionaries, which know "git", "hub", "data" and "dog".
  @MainActor @Suite struct SplitNameTests {
    @Test(arguments: [
      ("git hubem", "GitHubem", "GitHub", "git hub"), ("Git Hubem", "GitHubem", "GitHub", "Git Hub"),
      ("data dogiem", "Datadogiem", "Datadog", "data dog"), ("data doga", "Datadoga", "Datadog", "data dog"),
      ("data dogu", "Datadogu", "Datadog", "data dog"), ("post manem", "Postmanem", "Postman", "post man"),
      ("tail winda", "Tailwinda", "Tailwind", "tail wind"),
    ])
    func listsASplitNameWithoutItsEnding(
      heard: String, written: String, term: String, spelling: String
    ) async throws {
      for entries in [[], [Vocabulary.Entry(term: term)]] {
        try await withStore(SystemDictionary(), entries) { store in
          let text = "Mamy to w \(heard) od dawna."
          let range = try #require(text.range(of: heard))
          await store.save(range, in: text, as: term, written: written)
          await store.finish()
          #expect(store.words.map(\.entry) == [.init(term: term, wrongSpellings: [spelling])])
          for (said, expected) in [(heard, written), (written, written), (term, term)] {
            let result = await store.processor.process(try #require(.init("Mamy to w \(said) od dawna.")))
            #expect(result.text == "Mamy to w \(expected) od dawna.")
          }
        }
      }
    }

    @Test(arguments: [
      ("slak", "Slack"), ("nik", "Nike"), ("figm", "Figma"), ("ubunta", "Ubuntu"), ("ubunty", "Ubuntu"),
      ("ubunt", "Ubuntu"), ("sentra", "Sentry"), ("shopif", "Shopify"), ("herok", "Heroku"),
      ("kafk", "Kafka"), ("ollam", "Ollama"), ("nvidi", "Nvidia"), ("postgress", "Postgres"),
      ("macik", "Maciek"), ("webpaca", "Webpack"),
    ])
    func listsAMishearingThatLeavesEveryFormRight(heard: String, name: String) async throws {
      #expect(try await spellings(afterSaving: heard, as: name, leaving: []) == [heard])
    }

    /// As a wrong spelling each would change the form beside it, such as "Wojtka" to "Wojteka".
    @Test(arguments: [
      ("play wrighcie", "Playwright", "Playwrighcie"), ("git hubem", "GitHub", "GitHubem"),
      ("wojtk", "Wojtek", "Wojtka"), ("maćk", "Maciek", "Maćka"), ("bartk", "Bartek", "Bartkiem"),
      ("tomk", "Tomek", "Tomka"), ("szczygł", "Szczygieł", "Szczygła"), ("toruni", "Toruń", "Torunia"),
      ("nvi dii", "Nvidia", "Nvidii"),
    ])
    func listsNothingThatChangesARightForm(heard: String, name: String, form: String) async throws {
      #expect(try await spellings(afterSaving: heard, as: name, leaving: [form]) == [])
    }

    /// Saves `heard` as `name` and dictates the same words, the name and `forms`.
    private func spellings(
      afterSaving heard: String, as name: String, leaving forms: [String]
    ) async throws -> [String]? {
      var spellings: [String]?
      try await withStore(SystemDictionary()) { store in
        let text = "Mamy to w \(heard) od dawna."
        await store.save(try #require(text.range(of: heard)), in: text, as: name, written: name)
        await store.finish()
        spellings = store.word(named: name)?.wrongSpellings
        for said in [name] + forms + (spellings ?? []) {
          let result = await store.processor.process(try #require(.init("Mamy to w \(said) od dawna.")))
          #expect(result.text == "Mamy to w \(said == heard ? name : said) od dawna.")
        }
      }
      return spellings
    }

    /// The corrector writes Cloudflare'em, so as a wrong spelling "cloud flarem" would lose its ending.
    @Test func listsNothingThatWritesAnotherForm() async throws {
      try await withStore(SystemDictionary()) { store in
        let pasted = "Mamy to w cloud flarem od dawna."
        let edited = "Mamy to w Cloudflarem od dawna."
        let range = try #require(pasted.range(of: "cloud flarem"))
        await store.save(range, in: pasted, as: "Cloudflare", written: "Cloudflarem")
        #expect(store.words.map(\.entry) == [.init(term: "Cloudflare")])
        let paste = pasted.startIndex..<pasted.endIndex
        #expect(await store.learnedWords(field: pasted, paste: paste, edited: edited) == [])
      }
    }
  }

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

    /// The person wrote on, with words that the paste has too, and then fixed the word.
    @Test(
      arguments: [5, 15, 60],
      [
        ("wersel", "Vercel", "wersel > Vercel"),
        ("do super bejsa", "do Supabase'a", "super bejsa > Supabase"),
        ("Wrzuć na wersela", "Wrzuć na Vercela", "wersela > Vercel"),
        ("Wrzuć wersela jutro", "Wrzuć Vercela jutro", "wersela > Vercel"),
        (
          "Jak skończysz te poprawki to wrzuć to na wersela i daj znać",
          "Jak skończysz te poprawki to wrzuć to na Vercela i daj znać", "wersela > Vercel"
        ),
      ])
    func offersTheMisheardWordBesideOwnWords(
      count: Int, fix: (pasted: String, edited: String, offer: String)
    ) async throws {
      let some =
        "potem sprawdzimy to jeszcze raz i na spokojnie opiszemy wszystko dla reszty zespołu w notatce"
        .split(separator: " ")
      let own = (0..<count).map { some[$0 % some.count] }.joined(separator: " ")
      let words = fix.edited.split(separator: " ")
      for place in 0...words.count {
        let edited = (words[..<place] + [own[...]] + words[place...]).joined(separator: " ")
        #expect(try await offers(fix.pasted, edited) == [fix.offer], "\(edited)")
      }
      guard words.count > 1 else { return }
      #expect(try await offers(fix.pasted, "\(own) \(fix.edited) \(own)") == [fix.offer])
    }

    @Test(arguments: [
      ("Mamy to w wersela", "Mamy to w Vercela, Marek już wie", ["wersela > Vercel"]),
      ("Mamy to w wersela", "Mamy to w Vercela. Potem opiszę resztę", ["wersela > Vercel"]),
      (
        "Zapytaj o to wiktorja kowalsko", "Zapytaj o to Wiktoria Kowalska jeszcze dzisiaj wieczorem",
        ["wiktorja kowalsko > Wiktoria Kowalska"]
      ),
      // Only half of the name sounds like the word heard.
      ("Mamy to w opensi", "Mamy to w Open Sea od dawna", []),
      ("Mamy to w nołd", "Mamy to w Node.js od dawna", []),
    ])
    func offersTheWholeNameBesideOwnWords(pasted: String, edited: String, expected: [String]) async throws {
      #expect(try await offers(pasted, edited) == expected)
    }

    @Test func staysSilentWhenMostOfThePasteIsGone() async throws {
      #expect(
        try await offers(
          "Zróbmy to dzisiaj na wersela", "Jutro wszyscy razem wrzucamy poprawki na Vercela i idziemy dalej")
          == [])
    }

    /// As a wrong spelling "Nuwens" would lose the 's.
    @Test func listsNothingForAWordThatGetsItsPossessive() async throws {
      try await withStore(dictionary) { store in
        let pasted = "Look at Nuwens slides."
        let paste = pasted.startIndex..<pasted.endIndex
        let offer = try #require(
          await store.learnedWords(field: pasted, paste: paste, edited: "Look at Nguyen's slides.").first)
        await store.save(offer.range, in: pasted, as: offer.term, written: offer.written)
        #expect(store.words.map(\.entry) == [.init(term: "Nguyen")])
      }
    }

    @Test func saysWhereTheWordStandsInTheEditedField() async throws {
      try await withStore(dictionary) { store in
        let pasted = "Look at Nuwen's slides."
        let edited = "Please look at Nguyen's slides."
        let paste = pasted.startIndex..<pasted.endIndex
        let word = try #require(
          await store.learnedWords(field: pasted, paste: paste, edited: edited).first)
        #expect(edited[word.place] == "Nguyen")
      }
    }

    @Test func offersTheWordAsWrittenWhenItsBaseFormIsUncertain() async throws {
      #expect(
        try await offers("Jestem na obiedzie w Suałkach.", "Jestem na obiedzie w Suwałkach.")
          == ["Suałkach > Suwałkach"])
    }

    /// A person adds the word of each offer, and dictates the same text and then other forms of the name.
    @Test(arguments: [
      (
        "Zapytaj o to zustantę w pracy.", "Zapytaj o to Zustanda w pracy.",
        ["Zustand", "Zustandem", "Zustandowi"]
      ),
      ("Mam problem z supabejzem od rana.", "Mam problem z Supabasem od rana.", ["Supabase", "Supabase'a"]),
      ("Mamy to w grafenie od dawna.", "Mamy to w Grafanie od dawna.", ["Grafana", "Grafanę", "Grafaną"]),
    ])
    func aWordSavedWithAnEndingLeavesItsOtherFormsAlone(
      pasted: String, edited: String, forms: [String]
    ) async throws {
      try await withStore(dictionary) { store in
        let paste = pasted.startIndex..<pasted.endIndex
        let offer = try #require(
          await store.learnedWords(field: pasted, paste: paste, edited: edited).first)
        #expect(!offer.isBaseCertain)
        await store.save(
          offer.range, in: pasted, as: offer.term, written: offer.written, isBaseCertain: offer.isBaseCertain)
        await store.finish()
        #expect(store.words.map(\.entry.mayHaveEnding) == [true])
        for text in [edited] + forms.map({ "Mamy \($0) od dawna." }) {
          #expect(await store.processor.process(try #require(.init(text))).text == text)
        }
        #expect(await store.processor.process(try #require(.init(pasted))).text == edited)
      }
    }

    @Test(arguments: [
      ("Wrzuć to na wersela.", "Wrzuć to na Vercela."),
      ("We keep it in grafauna now.", "We keep it in Grafana now."),
      ("Podłącz to do super bejsa.", "Podłącz to do Supabase'a."),
    ])
    func knowsTheBaseForm(pasted: String, edited: String) async throws {
      try await withStore(dictionary) { store in
        let paste = pasted.startIndex..<pasted.endIndex
        #expect(
          await store.learnedWords(field: pasted, paste: paste, edited: edited).map(\.isBaseCertain) == [true]
        )
      }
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

    /// Without their own words, and with every word of a name.
    @Test(arguments: [
      ("wersel", "Vercel now", "Vercel"), ("wersel", "Vercel już", "Vercel"),
      ("wersel", "now Vercel", "Vercel"), ("wersel", "na Vercel", "Vercel"),
      ("wersel", "Vercel dziś rano", "Vercel"), ("wersel", "the new Vercel", "Vercel"),
      ("grafauna", "Grafana again", "Grafana"), ("grafauna", "nasza Grafana", "Grafana"),
      ("promethius", "Prometheus right away", "Prometheus"), ("supabejs", "Supabase już dziś", "Supabase"),
      ("opensi", "Open Sea", "Open Sea"), ("klodkod", "Claude Code", "Claude Code"),
      ("klodkod", "Claude code", "Claude code"), ("nekstdżejes", "Next.js", "Next.js"),
      ("nekstdżejes", "Next js", "Next js"), ("lapawoni", "La Pavoni", "La Pavoni"),
      ("wizualstudiokod", "Visual Studio Code", "Visual Studio Code"),
      ("wizualstudiokod", "Visual studio code", "Visual studio code"),
      ("sanfrancisko", "San Francisco", "San Francisco"),
      // No word has the capital that a name needs.
      ("wizualstudiokod", "visual studio code", nil),
    ])
    func tellsANameFromOwnWordsBesideIt(heard: String, written: String, term: String?) async throws {
      try await withStore(SystemDictionary()) { store in
        let pasted = "Mamy to w \(heard)"
        let offers = await store.learnedWords(
          field: pasted, paste: pasted.startIndex..<pasted.endIndex, edited: "Mamy to w \(written)")
        #expect(offers.map(\.term) == (term.map { [$0] } ?? []))
      }
    }

    /// Every word has a capital at the start of a sentence, so some names get no offer there. None is halved.
    @Test(arguments: [
      ("sanfrancisko", "San Francisco", "San Francisco"), ("sanantonjo", "San Antonio", "San Antonio"),
      ("annawiśnieska", "Anna Wiśniewska", "Anna Wiśniewska"), ("jankowalsky", "Jan Kowalski", nil),
      ("maksferstapen", "Max Verstappen", nil), ("elpasso", "El Paso", nil),
      ("san francisko", "San Francisco już dziś", "San Francisco"),
      ("san antonjo", "San Antonio już dziś", "San Antonio"),
      ("ana wiśnieska", "Anna Wiśniewska już dziś", "Anna Wiśniewska"),
      ("sanfrancisko", "San Francisco już dziś", nil), ("sanantonjo", "San Antonio już dziś", nil),
      ("annawiśnieska", "Anna Wiśniewska już dziś", nil), ("jankowalsky", "Jan Kowalski już dziś", nil),
      ("maksferstapen", "Max Verstappen już dziś", nil), ("elpasso", "El Paso już dziś", nil),
      ("wersel", "Vercel now", "Vercel"),
      // Nothing tells this from San Francisco.
      ("wersel", "Now Vercel", "Now Vercel"),
    ])
    func offersNoHalfOfANameThatStartsASentence(
      heard: String, written: String, term: String?
    ) async throws {
      try await withStore(SystemDictionary()) { store in
        let pasted = "\(heard) działa bez problemu"
        let offers = await store.learnedWords(
          field: pasted, paste: pasted.startIndex..<pasted.endIndex, edited: "\(written) działa bez problemu")
        #expect(offers.map(\.term) == (term.map { [$0] } ?? []))
      }
    }
  }

  /// A text in `language`, whose words are `ordinary`, `names` and `nouns`.
  private struct ForeignLanguage: WordDictionary {
    let language: OtherLanguage
    /// In the dictionary of `language`.
    var words: Set<String> = []
    /// In every dictionary.
    var names: Set<String> = []

    init(_ code: String, hasDictionary: Bool = true, words: Set<String> = [], names: Set<String> = []) {
      language = OtherLanguage(code: code, dictionaries: hasDictionary ? [code] : [])
      self.words = words
      self.names = names
    }

    /// The corrector's answers, as `SystemDictionary` gives them without a dictionary.
    func ordinary(
      among questions: Set<WordQuestion>, in text: String, patience: Duration
    ) async -> Set<WordQuestion> {
      language.dictionaries.isEmpty ? questions : questions.filter { words.contains($0.word) }
    }

    func answers(
      to questions: Set<WordQuestion>, in text: String, patience: Duration
    ) async -> (ordinary: Set<WordQuestion>, language: OtherLanguage?) {
      let ordinary = questions.filter { question in
        question.language == .notEnglish
          ? !names.contains(question.word) : words.union(names).contains(question.word)
      }
      return (ordinary, language)
    }
  }

  @MainActor @Suite struct OtherLanguageTests {
    private func learn(
      _ heard: String, _ written: String, in text: String, knowing dictionary: any WordDictionary,
      _ body: (VocabularyStore, LearnedWord?) async throws -> Void = { _, _ in }
    ) async throws -> LearnedWord? {
      var offer: LearnedWord?
      try await withStore(dictionary) { store in
        let pasted = text.replacing("_", with: heard)
        let paste = pasted.startIndex..<pasted.endIndex
        let offers = await store.learnedWords(
          field: pasted, paste: paste, edited: text.replacing("_", with: written))
        #expect(offers.count < 2)
        offer = offers.first
        if let offer {
          await store.save(
            offer.range, in: pasted, as: offer.term, written: offer.written,
            isBaseCertain: offer.isBaseCertain)
          await store.finish()
        }
        try await body(store, offer)
      }
      return offer
    }

    /// The word is saved, and the next dictation of the same text writes it as the person did.
    @Test(arguments: [
      ("es", "He subido la web a _ hoy.", "Bersel", "Vercel", "Vercel", true),
      ("fr", "Tu peux le voir sur _ demain.", "Doctolibre", "Doctolib", "Doctolib", true),
      ("de", "Ich finde _ Preise zu hoch.", "Wersels", "Vercels", "Vercels", false),
      ("de", "Wir fahren morgen nach _ ans Meer.", "Norderne", "Norderney", "Norderney", true),
      ("cs", "Jedeme zítra do města _ vlakem.", "Vyškof", "Vyškov", "Vyškov", false),
      ("cs", "Ten návrh najdeš ve _ dnes.", "figmje", "Figmě", "Figmě", false),
    ])
    func offersANameInALanguageWithADictionary(
      code: String, text: String, heard: String, written: String, term: String, isBaseCertain: Bool
    ) async throws {
      let dictionary = ForeignLanguage(code, names: ["Vercel", "Figma"])
      let offer = try await learn(heard, written, in: text, knowing: dictionary) { store, _ in
        let pasted = text.replacing("_", with: heard)
        let result = await store.processor.process(try #require(.init(pasted)))
        #expect(result.text == text.replacing("_", with: written))
      }
      #expect(offer?.term == term)
      #expect(offer?.isBaseCertain == isBaseCertain)
    }

    @Test(arguments: [
      ("ro", "Am urcat site-ul pe _ aseară.", "Versăl", "Vercel", "Vercel", true),
      ("ro", "Am instalat _ pe laptop ieri.", "Bitdifender", "Bitdefender", "Bitdefender", false),
      ("hu", "A terv ott van a _ már.", "Fikmában", "Figmában", "Figmában", false),
      ("hr", "Nova stranica je na _ danas.", "Verselu", "Vercelu", "Vercelu", false),
      ("uk", "Ми виклали сайт на _ вчора.", "Версель", "Vercel", "Vercel", true),
      ("bg", "Качихме сайта на _ вчера.", "Върсел", "Vercel", "Vercel", true),
      ("el", "Ανεβάσαμε τη σελίδα στο _ χθες.", "Βερσέλ", "Vercel", "Vercel", true),
      ("sr", "Код је већ на _ данас.", "Гитхабу", "GitHub-у", "GitHub-у", false),
    ])
    func offersANameInALanguageWithoutADictionary(
      code: String, text: String, heard: String, written: String, term: String, isBaseCertain: Bool
    ) async throws {
      let dictionary = ForeignLanguage(code, hasDictionary: false, names: ["Vercel", "Figma"])
      let offer = try await learn(heard, written, in: text, knowing: dictionary) { store, _ in
        let pasted = text.replacing("_", with: heard)
        let result = await store.processor.process(try #require(.init(pasted)))
        #expect(result.text == text.replacing("_", with: written))
      }
      #expect(offer?.term == term)
      #expect(offer?.isBaseCertain == isBaseCertain)
    }

    @Test(arguments: [
      // Another ordinary word, a typo in one, and a name in place of one
      ("de", "Der _ dauert eine Stunde.", "Vertrag", "Vortrag"),
      ("de", "Ich habe einen _ um drei.", "Temin", "Termin"),
      ("es", "Pedimos por _ esta noche.", "globo", "Glovo"),
      // Another person
      ("sv", "Jag ringer _ i morgon.", "Karin", "Carina"),
      // The same name in another form or case
      ("fi", "Sivusto on _ jo.", "Wercelissä", "Wercelillä"),
      ("ru", "Вчера я звонил _ после обеда.", "Гребеня", "Гребеню"),
    ])
    func staysSilentInALanguageWithADictionary(
      code: String, text: String, heard: String, written: String
    ) async throws {
      let dictionary = ForeignLanguage(
        code, words: ["globo", "Vertrag", "Hauptvortrag", "Haupttermin"], names: ["Karin", "Carina"])
      #expect(try await learn(heard, written, in: text, knowing: dictionary) == nil)
    }

    @Test(arguments: [
      // Ordinary words have no capital inside a sentence, and every word has one at its start.
      ("hu", "Ma a _ járata késik.", "vizer", "Vizir"),
      ("ro", "_ este prea mică acum.", "Versela", "Vercela"),
      // Nothing tells a name without a capital from an ordinary word.
      ("uk", "Ми виклали сайт на _ вчора.", "Версель", "vercel"),
      // Names that differ in a sound are two people.
      ("ro", "M-am văzut ieri cu _ acasă.", "Ioana", "Oana"),
      ("ro", "Am vorbit cu _ despre asta.", "Dumitrescu", "Dumitrașcu"),
      ("hu", "Ma ebédelni megyek _ délben.", "Annával", "Hannával"),
      ("uk", "Я говорила з _ про це.", "Марією", "Мариною"),
      ("hu", "Holnap _ jön hozzánk ebédre.", "Kis", "Kiss"),
      // Német is a German too, and saved it would change "német autót" as well.
      ("hu", "Felhívtam _ urat tegnap.", "Német", "Németh"),
      ("hu", "Felhívtam _ urat tegnap.", "Horvát", "Horváth"),
      ("hu", "Beszéltem _ úrral erről.", "Balogról", "Baloghról"),
      // The same name in another form
      ("hr", "Vidimo se u _ sutra.", "Zagrebu", "Zagreba"),
      ("uk", "Я подзвонив _ після обіду.", "Коваля", "Ковалю"),
      ("uk", "Ми довго говорили з _ про це.", "Ткачем", "Ткачам"),
      ("bg", "Говорих с _ след обяда.", "Учителю", "Учителя"),
      ("hu", "Tegnap beszéltem _ erről.", "Kováccsal", "Kovácsnak"),
      ("ro", "Am vorbit despre _ după prânz.", "Ciobanului", "Ciobanilor"),
    ])
    func staysSilentInALanguageWithoutADictionary(
      code: String, text: String, heard: String, written: String
    ) async throws {
      let dictionary = ForeignLanguage(
        code, hasDictionary: false, names: ["Anna", "Hanna", "Maria", "Marina", "Vercela"])
      #expect(try await learn(heard, written, in: text, knowing: dictionary) == nil)
    }
  }

  /// With the macOS dictionaries. Some of them have no words on most Macs, as the Romanian one.
  @MainActor @Suite struct ForeignTextTests {
    private func offers(_ pasted: String, _ edited: String) async throws -> [String] {
      var offers: [String] = []
      try await withStore(PatientDictionary()) { store in
        let paste = pasted.startIndex..<pasted.endIndex
        offers = await store.learnedWords(field: pasted, paste: paste, edited: edited).map(\.term)
      }
      return offers
    }

    @Test(arguments: [
      ("Am urcat site-ul nou pe Versăl aseară.", "Am urcat site-ul nou pe Vercel aseară."),
      ("Ми вчора виклали сайт на Версель.", "Ми вчора виклали сайт на Vercel."),
    ])
    func offersAMisheardName(pasted: String, edited: String) async throws {
      #expect(try await offers(pasted, edited) == ["Vercel"])
    }

    /// macOS takes this for another language, with little certainty.
    @Test func marksAPolishNameInAMixedText() async throws {
      let text = "Landing page hostujemy na netlifaju."
      try await withStore(PatientDictionary()) { store in
        let offers = await store.learnedWords(
          field: text, paste: text.startIndex..<text.endIndex, edited: "Landing page hostujemy na Netlify.")
        #expect(offers.map(\.term) == ["Netlify"])
        #expect(offers.map(\.isBaseCertain) == [false])
      }
    }

    @Test(arguments: [
      ("Ich habe einen Temin um drei.", "Ich habe einen Termin um drei."),
      ("Der Vertrag fehlt.", "Der Vortrag fehlt."),
      ("Neuer Temin morgen", "Neuer Termin morgen"),
      ("V Brně večer", "V Brno večer"),
      ("Hívd fel Annát", "Hívd fel Hannát"),
      // macOS takes Latvian for Dutch.
      ("Vakar bijām Liepājā pie draugiem visi kopā.", "Vakar bijām Liepājas pie draugiem visi kopā."),
      ("Ma ebédelni megyek Annával.", "Ma ebédelni megyek Hannával."),
      ("機会が故障しました。", "機械が故障しました。"),
    ])
    func staysSilentWhenNothingWasMisheard(pasted: String, edited: String) async throws {
      #expect(try await offers(pasted, edited) == [])
    }
  }

  struct ForeignTextLimitTests {
    /// The dictionaries are asked on the main actor.
    @Test func makesNoOfferWhenTheDictionariesAreBusy() async {
      let field = "Ich habe das Projekt auf Werssel gestellt."
      let edit = EditedPaste(
        field: field, paste: field.startIndex..<field.endIndex,
        edited: "Ich habe das Projekt auf Vercel gestellt.")
      let (started, start) = AsyncStream<Void>.makeStream()
      let busy = Task { @MainActor in
        start.finish()
        blockThread(seconds: 0.5)
      }
      for await _ in started {}
      var offers: [LearnedWord] = []
      let wait = await ContinuousClock().measure {
        offers = await edit.learnedWords(
          knowing: Vocabulary(), asking: SystemDictionary(), patience: .milliseconds(60))
      }
      #expect(offers == [])
      #expect(wait < .milliseconds(400))
      await busy.value
    }

    private func blockThread(seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }
  }
#endif
