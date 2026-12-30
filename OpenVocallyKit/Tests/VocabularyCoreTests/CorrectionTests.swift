import Testing

@testable import VocabularyCore

private let vocabulary = Vocabulary(entries: [
  .init(term: "GitHub", soundsLike: ["githab"]),
  .init(term: "Vercel", soundsLike: ["wersel"]),
  .init(term: "Claude", soundsLike: ["klod"]),
  .init(term: "Figma"),
  .init(term: "Tenzorka"),
  .init(term: "ZUS"),
  .init(term: "Cursor", soundsLike: ["kursor"]),
  .init(term: "Linear"),
  .init(term: "Kubernetes"),
  .init(term: "nginx", soundsLike: ["engine x"]),
  .init(term: "Tailscale"),
  .init(term: "WebSocket"),
  .init(term: "useState"),
  .init(term: "useMemo"),
  .init(term: "rollback"),
  .init(term: "InPost"),
  .init(term: "iPhone"),
  .init(term: "Vite", soundsLike: ["wit"]),
])

/// Terms that no dictionary has. The others, such as Cursor and Linear, are ordinary words too.
private let names: Set<String> = ["github", "vercel", "claude", "kubernetes"]

/// Corrects `text` with a dictionary that knows every word except `names` and `misheard`.
private func corrected(
  _ text: String, misheard: Set<String> = [], with vocabulary: Vocabulary = vocabulary
) -> String {
  let correction = VocabularyIndex(vocabulary).correction(of: text)
  let ordinary = correction.questions.filter { !names.union(misheard).contains($0.lowercased()) }
  return correction.corrected(ordinary: ordinary).text
}

@Suite struct SameLettersTests {
  @Test func writesTheTermInItsOwnCase() {
    #expect(corrected("Wrzuć to na github dzisiaj.", misheard: ["github"]) == "Wrzuć to na GitHub dzisiaj.")
  }

  @Test func joinsATermHeardAsSeveralWords() {
    #expect(
      corrected("Postaw kuber netes u siebie.", misheard: ["kuber", "netes"]) == "Postaw Kubernetes u siebie."
    )
  }

  @Test func usesASpokenForm() {
    #expect(corrected("Restart engine x tonight.", misheard: ["x"]) == "Restart nginx tonight.")
  }

  @Test(arguments: [
    ("Buduj to przez wit.", "Buduj to przez Vite."), ("Buduj to przez wi t.", "Buduj to przez wi t."),
    ("Buduj to witem.", "Buduj to witem."), ("Buduj to wid.", "Buduj to wid."),
  ])
  func usesASpokenFormOfThreeLettersOnlyAsAWholeWord(heard: String, written: String) {
    #expect(corrected(heard, misheard: ["wit", "wi", "t", "witem", "wid"]) == written)
  }

  @Test func leavesAnOrdinaryWordOfThreeLettersAlone() {
    #expect(corrected("Her wit saved the evening.") == "Her wit saved the evening.")
  }

  @Test func ignoresASpokenFormUnderThreeLetters() {
    let vocabulary = Vocabulary(entries: [.init(term: "Zod", soundsLike: ["zo"])])
    #expect(corrected("Sprawdź zo teraz.", misheard: ["zo"], with: vocabulary) == "Sprawdź zo teraz.")
  }

  @Test(arguments: [
    "Leży na github.com/acme/app od rana.", "Otwórz folder ~/github teraz.", "Zmienna use_state jest pusta.",
  ])
  func leavesPathsAndCodeAlone(_ text: String) {
    #expect(corrected(text, misheard: ["github"]) == text)
  }

  @Test func leavesATermThatIsAlreadyRight() {
    let text = "GitHub, GitHuba i Figmy nie ruszaj."
    #expect(corrected(text, misheard: ["github", "githuba", "figmy"]) == text)
  }
}

@Suite struct EndingTests {
  @Test(arguments: [
    ("werselu", "Vercelu"), ("githabie", "GitHubie"), ("gitabie", "GitHubie"), ("kloda", "Claude'a"),
    ("klodem", "Claude'em"), ("figmie", "Figmie"), ("zusu", "ZUS-u"), ("tenzorce", "Tenzorce"),
  ])
  func keepsThePolishEnding(heard: String, written: String) {
    #expect(corrected("Pogadamy o \(heard) jutro.", misheard: [heard]) == "Pogadamy o \(written) jutro.")
  }

  @Test func takesNoEndingFromAFunctionWord() {
    let vocabulary = Vocabulary(entries: [.init(term: "API", soundsLike: ["a pe i"])])
    #expect(corrected("Ape is a kind of animal.", with: vocabulary) == "Ape is a kind of animal.")
    #expect(corrected("Ape is a kind.", misheard: ["ape"], with: vocabulary) == "Ape is a kind.")
  }

  @Test(arguments: ["Deploye robimy w piątek.", "Mamy dwa wercele.", "Both superbases are down."])
  func leavesAnUnknownEndingAlone(_ text: String) {
    let vocabulary = Vocabulary(entries: [
      .init(term: "deploy", soundsLike: ["deploj"]), .init(term: "Vercel", soundsLike: ["wersel"]),
      .init(term: "Supabase"),
    ])
    #expect(corrected(text, misheard: ["deploye", "wercele", "superbases"], with: vocabulary) == text)
  }

  @Test func keepsTheEnglishPlural() {
    #expect(corrected("Both websockets dropped.", misheard: ["websockets"]) == "Both WebSockets dropped.")
  }
}

@Suite struct ApostropheTests {
  private static let vocabulary = Vocabulary(entries: [
    .init(term: "Supabase", soundsLike: ["superbase"]), .init(term: "Vercel"),
    .init(term: "Claude", soundsLike: ["klod"]), .init(term: "GitHub"), .init(term: "Kubernetes"),
    .init(term: "Tailscale"), .init(term: "API"), .init(term: "Figma"),
    .init(term: "Zod", soundsLike: ["zot"]),
    .init(term: "McDonald's"),
  ])

  @Test(arguments: [
    ("Superbase's free tier", "Supabase's free tier"), ("Read vercel's docs", "Read Vercel's docs"),
    ("It was klod's idea", "It was Claude's idea"), ("Githab’s status page", "GitHub’s status page"),
    ("Kubernetis's scheduler", "Kubernetes's scheduler"),
    ("Use Tailskale's network", "Use Tailscale's network"),
    ("Use Tail Skale's network", "Use Tailscale's network"), ("The api's limits", "The API's limits"),
    ("Open figma's canvas", "Open Figma's canvas"), ("It is zot's error", "It is Zod's error"),
    ("Superbase'll be down", "Supabase'll be down"),
    ("Supabase's and Claude's", "Supabase's and Claude's"),
    ("Weź klod'a", "Weź Claude'a"), ("Pogadaj z klod'em", "Pogadaj z Claude'em"),
    ("Weź Claude'a", "Weź Claude'a"),
  ])
  func keepsThePossessive(heard: String, written: String) {
    let ordinary: Set<String> = ["read", "it", "the", "use", "open", "is", "be", "down", "free", "error"]
    let correction = VocabularyIndex(Self.vocabulary).correction(of: heard)
    #expect(correction.corrected(ordinary: ordinary).text == written)
  }

  @Test(arguments: ["mcdonald's", "mcdonalds", "Macdonald's", "McDonald's"])
  func writesATermThatIsAPossessiveItself(_ heard: String) {
    let correction = VocabularyIndex(Self.vocabulary).correction(of: "Lunch at \(heard) today")
    #expect(correction.corrected(ordinary: ["lunch", "at", "today"]).text == "Lunch at McDonald's today")
  }

  @Test func leavesThePossessiveOfAnOrdinaryWordAlone() {
    #expect(corrected("Follow the cursor's tail.") == "Follow the cursor's tail.")
  }

  @Test func alwaysKeepsThePossessive() {
    let vocabulary = Vocabulary(entries: [.init(term: "Cursor", always: true)])
    #expect(corrected("Follow the cursor's tail.", with: vocabulary) == "Follow the Cursor's tail.")
  }
}

@Suite struct SymbolTests {
  private static func vocabulary(always: Bool) -> Vocabulary {
    let terms = [".npmrc", ".zshrc", "Kahoot!", "C++", "C#", ".NET", ".env", "--force"]
    return Vocabulary(entries: terms.map { .init(term: $0, always: always) })
  }

  @Test(
    arguments: [
      "Edit .npmrc and .zshrc now.", ".npmrc", "Play Kahoot! today", "Kahoot!", "Learn C++ and C# first.",
      "C++, C#, .NET", "Copy .env here", "Open ~/.npmrc now", "Open app/.env now", "Ship .NET.",
      "Push with --force now",
    ], [false, true])
  func leavesASymbolThatIsAlreadyThere(_ text: String, always: Bool) {
    let correction = VocabularyIndex(Self.vocabulary(always: always)).correction(of: text)
    #expect(correction.corrected(ordinary: []).text == text)
  }

  @Test(arguments: [
    ("Edit npmrc now", "Edit .npmrc now"), ("Edit NPMRC now", "Edit .npmrc now"),
    ("Edit .Npmrc now", "Edit .npmrc now"), ("Play kahoot today", "Play Kahoot! today"),
    ("Play kahoot! today", "Play Kahoot! today"), ("Play kahut! today", "Play Kahoot! today"),
    ("Learn c++ first", "Learn C++ first"), ("Learn c# first", "Learn C# first"),
    ("Learn C+ first", "Learn C++ first"), ("Use .net here", "Use .NET here"),
    ("Push with -force now", "Push with --force now"),
  ])
  func writesOnlyTheMissingSymbols(heard: String, written: String) {
    let correction = VocabularyIndex(Self.vocabulary(always: false)).correction(of: heard)
    #expect(correction.corrected(ordinary: ["edit", "play", "use"]).text == written)
  }

  @Test func doesNotTakeAnotherTermsSymbol() {
    let vocabulary = Vocabulary(entries: [.init(term: "C++", always: true)])
    #expect(corrected("Learn C# first", with: vocabulary) == "Learn C# first")
  }

  @Test func twoTermsDoNotShareOneSymbol() {
    let vocabulary = Vocabulary(entries: [.init(term: "Kahoot!"), .init(term: "!important")])
    let correction = VocabularyIndex(vocabulary).correction(of: "kahoot!Important")
    #expect(correction.corrected(ordinary: []).text == "Kahoot!Important")
  }

  @Test(arguments: ["Serwer CS padł", "Mam com", "Ta kahoota"])
  func addsNoEndingAfterASymbol(_ text: String) {
    let correction = VocabularyIndex(Self.vocabulary(always: false)).correction(of: text)
    #expect(correction.corrected(ordinary: []).text == text)
  }
}

@Suite struct SoundTests {
  @Test func writesATermThatSoundsClose() {
    #expect(corrected("Klaster kubernetis padł.", misheard: ["kubernetis"]) == "Klaster Kubernetes padł.")
  }

  @Test func leavesAWordThatSoundsDifferent() {
    #expect(corrected("Klaster cybernetyki padł.", misheard: ["cybernetyki"]) == "Klaster cybernetyki padł.")
  }

  @Test func leavesAShortWordThatIsNotQuiteTheTerm() {
    #expect(corrected("Kup nowy fikus.", misheard: ["fikus"]) == "Kup nowy fikus.")
  }

  @Test func doesNotGuessAtATermThatIsAnOrdinaryWord() {
    #expect(corrected("To jest lineal.", misheard: ["lineal"]) == "To jest lineal.")
  }
}

@Suite struct OrdinaryWordTests {
  @Test(arguments: [
    "Przesuń kursor na koniec linii.", "Zapłać linear fee today.", "Move the cursor down.",
    "Roll back the last change.", "We put a note in post yesterday.",
  ])
  func leavesOrdinaryWordsAlone(_ text: String) {
    #expect(corrected(text) == text)
  }

  @Test(arguments: [
    "We use state from the previous run.", "Use memo pads for the workshop.",
    "They use memo pads at the office.",
    "You need to use state funds for that.", "The terms of use state that you agree.",
    "The tail scale of a pike is small.", "Tail scale patterns differ between lizards.",
    "Fish lose tail scales in a fight.", "We web socket parts together.",
    "Do not worry if I phone you late.",
  ])
  func leavesEnglishProseThatLooksLikeASplitTerm(_ text: String) {
    #expect(corrected(text) == text)
  }

  @Test(arguments: [
    ("Przenieś ten filtr do use state i sprawdź.", "Przenieś ten filtr do useState i sprawdź."),
    ("Use memo jest tu zbędne.", "useMemo jest tu zbędne."),
    ("Czy tail scale działa u ciebie?", "Czy Tailscale działa u ciebie?"),
    ("This use state is never read.", "This useState is never read."),
    ("The web socket closes after a minute.", "The WebSocket closes after a minute."),
    ("Can web socket messages wait?", "Can WebSocket messages wait?"),
    ("Log in to Tail Scale first.", "Log in to Tailscale first."),
  ])
  func joinsOrdinaryWordsWhereTheyAreTheTerm(heard: String, written: String) {
    #expect(corrected(heard) == written)
  }

  @Test func alwaysReplacesTheOrdinaryWordToo() {
    let vocabulary = Vocabulary(entries: [.init(term: "Cursor", soundsLike: ["kursor"], always: true)])
    #expect(
      corrected("Otwórz to w kursorze, w kursor wklej resztę, cursor poczeka.", with: vocabulary)
        == "Otwórz to w Cursorze, w Cursor wklej resztę, Cursor poczeka.")
  }

  @Test func alwaysDoesNotReplaceAnOrdinaryWordThatOnlySoundsClose() {
    let vocabulary = Vocabulary(entries: [.init(term: "Codex", soundsLike: ["kodeks"], always: true)])
    #expect(corrected("Zmienili kodeksy i kodery.", with: vocabulary) == "Zmienili Codexy i kodery.")
  }

  @Test func leavesTextInAnotherLanguageAlone() {
    let text = "Wir nehmen morgen den frühen Zug nach Köln und essen unterwegs."
    #expect(corrected(text) == text)
  }
}

@Suite struct TextShapeTests {
  @Test func keepsPunctuationAroundATerm() {
    #expect(
      corrected("(wersel), \"githab\" i kubernetis!", misheard: ["wersel", "githab", "kubernetis"])
        == "(Vercel), \"GitHub\" i Kubernetes!")
  }

  @Test func capitalizesALowercaseTermOnlyWhereTheSentenceStarts() {
    let vocabulary = Vocabulary(entries: [.init(term: "webhook", soundsLike: ["łebhuk"])])
    #expect(
      corrected("Łebhuk padł. Potem łebhuk wstał.", misheard: ["łebhuk"], with: vocabulary)
        == "Webhook padł. Potem webhook wstał.")
  }

  @Test func doesNotJoinWordsAcrossANewLineOrAComma() {
    let text = "Lista: kuber\nnetes, kuber, netes"
    #expect(corrected(text, misheard: ["kuber", "netes"]) == text)
  }

  @Test func keepsNewLines() {
    #expect(corrected("wersel\n\ngithab\n", misheard: ["wersel", "githab"]) == "Vercel\n\nGitHub\n")
  }

  @Test(arguments: ["", " ", "...", "👍🏽 ok"])
  func leavesATextWithoutTermsAsItIs(_ text: String) {
    #expect(corrected(text) == text)
  }

  @Test func anEmptyVocabularyChangesNothing() {
    let correction = VocabularyIndex(Vocabulary()).correction(of: "wersel i githab")
    #expect(correction.questions.isEmpty)
    #expect(correction.corrected(ordinary: []).text == "wersel i githab")
  }

  @Test func aCancelledTaskFindsNothing() async {
    let index = VocabularyIndex(vocabulary)
    let questions = await Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return index.correction(of: "wersel i githab").questions
    }.value
    #expect(questions.isEmpty)
  }

  @Test func aTermWithoutLettersIsIgnored() {
    #expect(
      corrected("Raz, dwa.", with: Vocabulary(entries: [.init(term: ""), .init(term: "!")])) == "Raz, dwa.")
  }
}

@Suite struct CorrectedTextTests {
  private func parts(_ text: String, ordinary: Set<String> = []) -> [CorrectedText.Part] {
    VocabularyIndex(vocabulary).correction(of: text).corrected(ordinary: ordinary).parts
  }

  @Test func namesWhatWasHeardInEveryPlaceItChanged() {
    #expect(
      parts("Na wersel, przez engine x.") == [
        .kept("Na "), .changed(text: "Vercel", heard: "wersel", term: "Vercel"), .kept(", przez "),
        .changed(text: "nginx", heard: "engine x", term: "nginx"), .kept("."),
      ])
  }

  @Test func namesTheTermOfAnInflectedForm() {
    #expect(parts("wersela") == [.changed(text: "Vercela", heard: "wersela", term: "Vercel")])
  }

  @Test func marksNeitherAWrittenTermNorAnOrdinaryWord() {
    #expect(parts("Vercel and kursor", ordinary: ["kursor"]) == [.kept("Vercel and kursor")])
  }

  @Test func givesBackTheTextAsItWasHeard() {
    let text = "(wersel's) i githab-a 👩‍💻 klod\n"
    #expect(VocabularyIndex(vocabulary).correction(of: text).corrected(ordinary: []).heard == text)
  }
}
