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
  return correction.text(ordinary: ordinary)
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

  @Test func ignoresASpokenFormUnderFourLetters() {
    #expect(corrected("Buduj to przez wit.", misheard: ["wit"]) == "Buduj to przez wit.")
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

  @Test func keepsTheEnglishPlural() {
    #expect(corrected("Both websockets dropped.", misheard: ["websockets"]) == "Both WebSockets dropped.")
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
    #expect(correction.text(ordinary: []) == "wersel i githab")
  }

  @Test func aTermWithoutLettersIsIgnored() {
    #expect(
      corrected("Raz, dwa.", with: Vocabulary(entries: [.init(term: ""), .init(term: "!")])) == "Raz, dwa.")
  }
}
