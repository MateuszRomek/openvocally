import Testing

@testable import VocabularyCore

private let vocabulary = Vocabulary(entries: [
  .init(term: "GitHub", wrongSpellings: ["githab"]),
  .init(term: "Vercel", wrongSpellings: ["wersel"]),
  .init(term: "Claude", wrongSpellings: ["klod"]),
  .init(term: "Figma"),
  .init(term: "Tenzorka"),
  .init(term: "ZUS"),
  .init(term: "Cursor", wrongSpellings: ["kerser"]),
  .init(term: "Linear"),
  .init(term: "Kubernetes"),
  .init(term: "nginx", wrongSpellings: ["engine x"]),
  .init(term: "Tailscale"),
  .init(term: "WebSocket"),
  .init(term: "useState"),
  .init(term: "useMemo"),
  .init(term: "rollback"),
  .init(term: "InPost"),
  .init(term: "iPhone"),
  .init(term: "Vite", wrongSpellings: ["wit"]),
])

/// Terms that no dictionary has. The others, such as Cursor and Linear, are ordinary words too.
private let names: Set<String> = ["github", "vercel", "claude", "kubernetes"]

extension Correction {
  /// Each of the words is ordinary in every language.
  fileprivate func text(ordinary words: Set<String>) -> String {
    text(ordinary: questions.filter { words.contains($0.word) })
  }
}

/// The others are Polish too, for a dictionary that knows everything.
private let english: Set<String> = ["use", "memo", "state", "tail", "scale", "cloud", "code"]

/// Corrects `text` with a dictionary that knows every word except `names` and `misheard`.
private func corrected(
  _ text: String, misheard: Set<String> = [], with vocabulary: Vocabulary = vocabulary
) -> String {
  let correction = VocabularyIndex(vocabulary).correction(of: text)
  let ordinary = correction.questions.filter {
    let word = $0.word.lowercased()
    return !names.union(misheard).contains(word) && !($0.language == .polish && english.contains(word))
  }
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

  @Test(arguments: [
    ("wersel", "Vercel"), ("na wersel i", "na Vercel i"), ("netes", "Kubernetes"),
    ("i kuber", "i Kubernetes"), ("Wrzuć", "Wrzuć"), ("teraz.", "teraz."),
  ])
  func givesThePartForARange(heard: String, written: String) throws {
    let text = "Wrzuć na wersel i kuber netes teraz."
    let correction = VocabularyIndex(vocabulary).correction(of: text)
    #expect(correction.text(of: try #require(text.range(of: heard)), ordinary: []) == written)
  }

  @Test func usesAWrongSpelling() {
    #expect(corrected("Restart engine x tonight.", misheard: ["x"]) == "Restart nginx tonight.")
  }

  @Test(arguments: [
    ("Buduj to przez wit.", "Buduj to przez Vite."), ("Buduj to przez wi t.", "Buduj to przez wi t."),
    ("Buduj to witem.", "Buduj to witem."), ("Buduj to wid.", "Buduj to wid."),
  ])
  func usesAWrongSpellingOfThreeLettersOnlyAsAWholeWord(heard: String, written: String) {
    #expect(corrected(heard, misheard: ["wit", "wi", "t", "witem", "wid"]) == written)
  }

  @Test func ignoresAWrongSpellingUnderThreeLetters() {
    let vocabulary = Vocabulary(entries: [.init(term: "Zod", wrongSpellings: ["zo"])])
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

  /// The `e` of Claude is silent, so the ending takes its place in the text and not in the term.
  @Test func keepsAnEndingInThePlaceOfASilentE() {
    #expect(
      corrected("Zapytaj o to razem z claudem.", misheard: ["claudem"]) == "Zapytaj o to razem z Claude'em.")
  }

  @Test func takesNoEndingFromAFunctionWord() {
    let vocabulary = Vocabulary(entries: [.init(term: "API", wrongSpellings: ["a pe i"])])
    #expect(corrected("Ape is a kind of animal.", with: vocabulary) == "Ape is a kind of animal.")
    #expect(corrected("Ape is a kind.", misheard: ["ape"], with: vocabulary) == "Ape is a kind.")
    let name = Vocabulary(entries: [.init(term: "Adam")])
    #expect(corrected("Potem Ada ma czas.", misheard: ["ada"], with: name) == "Potem Ada ma czas.")
  }

  @Test(arguments: ["Deploye robimy w piątek.", "Mamy dwa wercele.", "Both superbases are down."])
  func leavesAnUnknownEndingAlone(_ text: String) {
    let vocabulary = Vocabulary(entries: [
      .init(term: "deploy", wrongSpellings: ["deploj"]), .init(term: "Vercel", wrongSpellings: ["wersel"]),
      .init(term: "Supabase"),
    ])
    #expect(corrected(text, misheard: ["deploye", "wercele", "superbases"], with: vocabulary) == text)
  }

  @Test func keepsTheEnglishPlural() {
    #expect(corrected("Both websockets dropped.", misheard: ["websockets"]) == "Both WebSockets dropped.")
  }

  private static let learned = Vocabulary(entries: [
    .init(term: "Jagielski", wrongSpellings: ["Jagelski"]), .init(term: "Postgres"), .init(term: "Netlify"),
    .init(term: "Jakuszyce", wrongSpellings: ["Jakuszice"]), .init(term: "Nice", wrongSpellings: ["nice"]),
    .init(term: "Ikea"), .init(term: "deploy", wrongSpellings: ["diploj"]),
    .init(term: "device", wrongSpellings: ["dewajs"]),
  ])

  @Test(arguments: [
    ("Jagelskiego", "Jagielskiego"), ("Jagelskiemu", "Jagielskiemu"), ("Jagelskim", "Jagielskim"),
    ("Jagelskich", "Jagielskich"), ("Jagelskimi", "Jagielskimi"),
  ])
  func keepsTheEndingOfANameLikeAnAdjective(heard: String, written: String) {
    #expect(
      corrected("To dla \(heard) jutro.", misheard: [heard.lowercased()], with: Self.learned)
        == "To dla \(written) jutro.")
  }

  /// The Polish dictionary of macOS knows "postgres".
  @Test(arguments: ["post gress", "Post gress", "postgress", "Postgress"])
  func takesNoPluralFromADoubledLastLetter(heard: String) {
    #expect(
      corrected("Restart \(heard) tonight.", misheard: ["gress", "postgress"], with: Self.learned)
        == "Restart Postgres tonight.")
  }

  @Test(arguments: [
    "Mr EU nic.", "The Pula skim milk.", "It is a Tex ass thing.", "It was a cross word.",
    "To nie da nic dobrego.",
  ])
  func joinsNoOrdinaryWordsIntoAnotherFormOfAName(_ text: String) {
    let names = Vocabulary(entries: [
      .init(term: "Eunice"), .init(term: "Pulaski"), .init(term: "Texas"), .init(term: "Da Nice"),
      .init(term: "Kros", wrongSpellings: ["cros"]),
    ])
    #expect(corrected(text, with: names) == text)
  }

  @Test(arguments: [
    ("netlifaju", "Netlify'u"), ("netlifaja", "Netlify'a"), ("netlifajem", "Netlify'em"),
    ("diploju", "deployu"),
  ])
  func putsAnApostropheOnlyAfterAVowelY(heard: String, written: String) {
    #expect(
      corrected("Mówię o \(heard) jutro.", misheard: [heard, "netlify"], with: Self.learned)
        == "Mówię o \(written) jutro.")
  }

  @Test(arguments: [
    ("Jakuszicach", "Jakuszycach"), ("Jakuszicami", "Jakuszycami"), ("Jakuszicom", "Jakuszycom"),
    ("Jakuszic", "Jakuszyc"), ("ikei", "Ikei"), ("dewajsach", "device'ach"),
  ])
  func keepsTheEndingOfAPluralNameAndOfOneInEa(heard: String, written: String) {
    #expect(
      corrected("Mówię o \(heard) jutro.", misheard: [heard.lowercased()], with: Self.learned)
        == "Mówię o \(written) jutro.")
  }

  /// "nic" is what `nice` has left without its `e`.
  @Test func leavesAnOrdinaryWordThatLooksLikeAPluralNameAlone() {
    #expect(corrected("Już nic nie mam.", with: Self.learned) == "Już nic nie mam.")
  }
}

@Suite struct ApostropheTests {
  private static let vocabulary = Vocabulary(entries: [
    .init(term: "Supabase", wrongSpellings: ["superbase"]), .init(term: "Vercel"),
    .init(term: "Claude", wrongSpellings: ["klod"]), .init(term: "GitHub"), .init(term: "Kubernetes"),
    .init(term: "Tailscale"), .init(term: "API"), .init(term: "Figma"),
    .init(term: "Zod", wrongSpellings: ["zot"]),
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
    #expect(correction.text(ordinary: ordinary) == written)
  }

  @Test(arguments: ["mcdonald's", "mcdonalds", "Macdonald's", "McDonald's"])
  func writesATermThatIsAPossessiveItself(_ heard: String) {
    let correction = VocabularyIndex(Self.vocabulary).correction(of: "Lunch at \(heard) today")
    #expect(correction.text(ordinary: ["lunch", "at", "today"]) == "Lunch at McDonald's today")
  }

  @Test func leavesThePossessiveOfAnOrdinaryWordAlone() {
    #expect(corrected("Follow the cursor's tail.") == "Follow the cursor's tail.")
  }

  @Test func aWrongSpellingKeepsThePossessive() {
    let vocabulary = Vocabulary(entries: [.init(term: "Cursor", wrongSpellings: ["cursor"])])
    #expect(corrected("Follow the cursor's tail.", with: vocabulary) == "Follow the Cursor's tail.")
  }

  @Test func aPossessiveInAWrongSpellingGoesAsAWhole() {
    let vocabulary = Vocabulary(entries: [.init(term: "Levis", wrongSpellings: ["levi's"])])
    #expect(corrected("Buy levi's today.", with: vocabulary) == "Buy Levis today.")
  }
}

@Suite struct SymbolTests {
  private static func vocabulary(listed: Bool = false) -> Vocabulary {
    let terms = [".npmrc", ".zshrc", "Kahoot!", "C++", "C#", ".NET", ".env", "--force"]
    return Vocabulary(
      entries: terms.map {
        .init(term: $0, wrongSpellings: listed ? [$0.filter(\.isLetter).lowercased()] : [])
      })
  }

  @Test(
    arguments: [
      "Edit .npmrc and .zshrc now.", ".npmrc", "Play Kahoot! today", "Kahoot!", "Learn C++ and C# first.",
      "C++, C#, .NET", "Copy .env here", "Open ~/.npmrc now", "Open app/.env now", "Ship .NET.",
      "Push with --force now",
    ], [false, true])
  func leavesASymbolThatIsAlreadyThere(_ text: String, listed: Bool) {
    let correction = VocabularyIndex(Self.vocabulary(listed: listed)).correction(of: text)
    #expect(correction.text(ordinary: Set<String>()) == text)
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
    let correction = VocabularyIndex(Self.vocabulary()).correction(of: heard)
    #expect(correction.text(ordinary: ["edit", "play", "use"]) == written)
  }

  @Test func doesNotTakeAnotherTermsSymbol() {
    let vocabulary = Vocabulary(entries: [.init(term: "C++")])
    #expect(corrected("Learn C# first", misheard: ["c"], with: vocabulary) == "Learn C# first")
  }

  @Test func twoTermsDoNotShareOneSymbol() {
    let vocabulary = Vocabulary(entries: [.init(term: "Kahoot!"), .init(term: "!important")])
    let correction = VocabularyIndex(vocabulary).correction(of: "kahoot!Important")
    #expect(correction.text(ordinary: Set<String>()) == "Kahoot!Important")
  }

  @Test(arguments: ["Serwer CS padł", "Mam com", "Ta kahoota"])
  func addsNoEndingAfterASymbol(_ text: String) {
    let correction = VocabularyIndex(Self.vocabulary()).correction(of: text)
    #expect(correction.text(ordinary: Set<String>()) == text)
  }
}

@Suite struct SoundTests {
  @Test func writesATermThatSoundsClose() {
    #expect(corrected("Klaster kubernetis padł.", misheard: ["kubernetis"]) == "Klaster Kubernetes padł.")
  }

  /// Letters without a sound in `SoundKey`, beside and inside what was misheard.
  @Test(arguments: ["στο", "في", "में", "今日は", "部署", "오늘", "это"])
  func aCloseMatchNeverTakesAWordInAnotherScript(word: String) {
    let texts = [
      ("\(word) wersal \(word)", "\(word) Vercel \(word)"), ("\(word)-wersal", "\(word)-Vercel"),
      ("kuber \(word) netis", "kuber \(word) netis"), ("\(word)wersal\(word)", "\(word)wersal\(word)"),
    ]
    for (heard, written) in texts {
      #expect(
        VocabularyIndex(vocabulary).correction(of: heard).text(ordinary: Set<WordQuestion>()) == written)
    }
  }

  @Test func leavesAWordThatSoundsDifferent() {
    #expect(corrected("Klaster cybernetyki padł.", misheard: ["cybernetyki"]) == "Klaster cybernetyki padł.")
  }

  @Test func leavesAShortWordThatIsNotQuiteTheTerm() {
    let text = "Kupił wczoraj obiektyw Sigma."
    #expect(corrected(text, misheard: ["figma", "sigma"]) == text)
  }

  @Test func doesNotGuessAtATermThatIsAnOrdinaryWord() {
    #expect(corrected("Move the curser down.", misheard: ["curser"]) == "Move the curser down.")
  }

  /// "do Kerra" sounds like Dockera, and "Benn to" like Bento.
  @Test(arguments: ["Zadzwoń do Kerra jutro.", "Potem Benn to naprawił."])
  func aCloseMatchNeverTakesAFunctionWord(_ text: String) {
    let vocabulary = Vocabulary(entries: [.init(term: "Docker"), .init(term: "Bento")])
    #expect(corrected(text, misheard: ["docker", "bento", "kerra", "benn"], with: vocabulary) == text)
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

  private static let listed = Vocabulary(entries: [
    .init(term: "Tony", wrongSpellings: ["to nie"]),
    .init(term: "Claude Code", wrongSpellings: ["cloud code"]),
    .init(term: "Cursor", wrongSpellings: ["kursor"]), .init(term: "Codex", wrongSpellings: ["kodeks"]),
    .init(term: "Linear", wrongSpellings: ["linear"]), .init(term: "props", wrongSpellings: ["propsy"]),
    .init(term: "Vite", wrongSpellings: ["wit"]), .init(term: "Kate", wrongSpellings: ["post gres"]),
  ])

  @Test(arguments: [
    ("Przesuń kursor na koniec.", "Przesuń Cursor na koniec."), ("Ale to nie jest to.", "Ale Tony jest to."),
    ("Keep the Cloud Code here.", "Keep the Claude Code here."),
    ("It has a linear scale.", "It has a Linear scale."),
    ("Her wit saved the evening.", "Her Vite saved the evening."),
    ("Przekaż propsy dalej.", "Przekaż props dalej."),
    ("Zmienili kodeksy i kodeksu nie ma.", "Zmienili Codexy i Codexu nie ma."),
    ("Otwórz to w kursorze.", "Otwórz to w Cursorze."),
  ])
  func alwaysReplacesAWrongSpelling(heard: String, written: String) {
    #expect(corrected(heard, with: Self.listed) == written)
  }

  @Test(arguments: [
    ("Run cloud code-review now.", "Run Claude Code-review now."),
    ("Run cloud code-based tools.", "Run Claude Code-based tools."),
    // Not with other spaces than it is listed with, and not what nobody listed.
    ("Run clo ud code-review now.", "Run clo ud code-review now."),
    ("We do post gres-like things.", "We do Kate-like things."),
    ("We do postgres-like things.", "We do postgres-like things."),
  ])
  func replacesAWrongSpellingOfSeveralWordsBeforeAHyphen(heard: String, written: String) {
    #expect(corrected(heard, with: Self.listed) == written)
  }

  @Test func leavesWordsBeforeAHyphenThatNobodyListedAlone() {
    let text = "We do in post-processing and visual studio-like things."
    let vocabulary = Vocabulary(entries: [.init(term: "InPost"), .init(term: "Visual Studio")])
    #expect(corrected(text, misheard: ["in", "post"], with: vocabulary) == text)
  }

  /// "Claude" alone is a wrong spelling, and "claude code" in another case.
  @Test(arguments: [
    ("To Claude Code-owy styl.", "To Claude Code-owy styl."),
    ("Compare Claude Code/Codex now.", "Compare Claude Code/Codex now."),
    ("Ask Claude now.", "Ask Claude Code now."), ("Ask Claude-like tools.", "Ask Claude Code-like tools."),
    ("Run claude code-review now.", "Run Claude Code-review now."),
  ])
  func doesNotRepeatATermThatIsAlreadyThere(heard: String, written: String) {
    let vocabulary = Vocabulary(entries: [
      .init(term: "Claude Code", wrongSpellings: ["Claude", "claude code"])
    ])
    #expect(corrected(heard, with: vocabulary) == written)
  }

  /// A spelling is refused exactly when a dictation of it stays as it was heard.
  @Test(arguments: [
    ("foo/bar", VocabularyIndex.SpellingProblem.hasSymbols), ("x & yz", .hasSymbols),
    ("foo_bar", .hasSymbols), ("@kursor", .hasSymbols), ("kursor/", .hasSymbols), ("kot, pies", .hasSymbols),
    ("ej", .tooShort), ("one two three four five", .tooLong), ("kursor", nil), ("to nie", nil),
    ("post-gres", nil), ("node.js", nil), (".env", nil), ("kahut!", nil), ("levi's", nil),
  ])
  func refusesASpellingThatCannotWork(spelling: String, problem: VocabularyIndex.SpellingProblem?) {
    #expect(VocabularyIndex.problem(with: spelling) == problem)
    let vocabulary = Vocabulary(entries: [.init(term: "Zed", wrongSpellings: [spelling])])
    #expect(
      (corrected("Mam \(spelling) tutaj", with: vocabulary) == "Mam \(spelling) tutaj") == (problem != nil))
  }

  /// The term's own letters, a close sound, and listed letters with other spaces.
  @Test(arguments: [
    "Please move the cursor.", "Zmienili kodery.", "To jest kod eks.", "Tonie statek.", "Leży tu postgres.",
  ])
  func leavesAnOrdinaryWordThatNobodyListedAlone(_ text: String) {
    #expect(corrected(text, with: Self.listed) == text)
  }

  @Test func leavesOrdinaryEnglishWordsWithOtherSpacesAloneInPolishToo() {
    let vocabulary = Vocabulary(entries: [.init(term: "Claude Code", wrongSpellings: ["cloudcode"])])
    let text = "Otwórz to w cloud code dzisiaj."
    #expect(corrected(text, with: vocabulary) == text)
  }

  @Test(arguments: [
    ("To jest super baza dla nas.", "To jest super baza dla nas."),
    ("Otwórz visual studio.", "Otwórz Visual Studio."),
  ])
  func leavesTheOwnWordsOfATermAloneWhereTheyAreOrdinary(heard: String, written: String) {
    let vocabulary = Vocabulary(entries: [.init(term: "SuperBaza"), .init(term: "Visual Studio")])
    #expect(corrected(heard, with: vocabulary) == written)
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
    let vocabulary = Vocabulary(entries: [.init(term: "webhook", wrongSpellings: ["łebhuk"])])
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
    #expect(correction.text(ordinary: Set<String>()) == "wersel i githab")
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
