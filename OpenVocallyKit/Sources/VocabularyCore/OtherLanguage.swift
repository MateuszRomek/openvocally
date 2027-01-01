#if FEATURE_LEARN_FROM_EDITS
  import Foundation

  /// A language that is neither Polish nor English.
  public struct OtherLanguage: Sendable {
    /// What a name can get at its end in a sentence.
    enum Endings: Sendable {
      case none
      /// German and Swedish Trellos.
      case genitive
      /// Czech Slacku, Hungarian Slackben.
      case any
    }

    /// The ISO 639 code. Nil when the text is too short to tell, and may be Polish or English too.
    public let code: String?
    /// Without a dictionary nothing tells an ordinary word from a misheard name.
    public let hasDictionary: Bool
    let endings: Endings
    /// An article or a preposition joins a name that starts with a vowel: "l'Occitane", "dell'Ansa".
    let joinsArticles: Bool

    public init(code: String?, hasDictionary: Bool) {
      self.code = code
      self.hasDictionary = hasDictionary
      endings =
        switch code {
        case "fr", "es", "it", "pt", "ca", "gl", "bg", "mk": .none
        case "de", "nl", "sv", "da", "nb", "nn", "no": .genitive
        default: .any
        }
      joinsArticles = ["fr", "it", "ca"].contains(code)
    }

    var isCertain: Bool { code != nil }
  }

  /// What the dictionaries say about the words of an edit. Each set holds the words as they were asked.
  public struct WordKnowledge: Sendable {
    /// The dictionary of the text's language or the English one has the word, in this case or in lowercase.
    /// For a text too short to tell its language, any dictionary counts.
    public var ordinary: Set<String> = []
    /// The English dictionary has the word in this case.
    public var english: Set<String> = []
    /// A dictionary has the word with this capital only. In a language without a dictionary any of them
    /// counts, because all have the same common names.
    public var names: Set<String> = []
    /// The names that the dictionaries of two languages have. Each alone has some that are parts of other words.
    public var commonNames: Set<String> = []
    /// Ordinary nouns with the capital that German gives them. They are in `ordinary` too.
    public var nouns: Set<String> = []

    public init() {}
  }

  /// The rule for a text in another language.
  struct OtherLanguageRule: LearningRule {
    /// A shorter name is another one when a sound changes: Elena and Ilona.
    private static let fewestSounds = 6
    /// Hungarian Ilonával has one of three letters.
    private static let longestEnding = 3
    private static let shortestName = 4

    let paste: EditedPaste
    let entries: [Vocabulary.Entry]
    let language: OtherLanguage
    let knowledge: WordKnowledge

    static func questions(about replacements: [EditedPaste.Replacement]) -> Set<String> {
      replacements.reduce(into: []) { questions, replacement in
        for word in replacement.heard + replacement.written {
          questions.formUnion(stems(of: word.original))
          questions.insert(String(word.original.dropLast()))
          let bases = Ending.bases(of: word.original)
          questions.formUnion(bases.union(bases.map { $0.lowercased() }))
        }
      }
    }

    func isOrdinary(_ word: String) -> Bool { knowledge.ordinary.contains(word) }

    func isName(_ words: ArraySlice<Word>) -> Bool {
      guard let first = words.first else { return false }
      if words.contains(where: { $0.original.dropFirst().contains(where: \.isUppercase) }) { return true }
      guard first.original.first?.isUppercase == true,
        !words.allSatisfy({ knowledge.nouns.contains($0.original) })
      else { return false }
      return !first.startsSentence
        || words.allSatisfy {
          knowledge.names.contains($0.original)
            || language.endings == .genitive && $0.original.hasSuffix("s")
              && knowledge.names.contains(String($0.original.dropLast()))
        }
    }

    func term(for written: String) -> (String, isBaseCertain: Bool) {
      let stem = String(written.dropLast())
      let bases: Set<String> =
        switch language.endings {
        case .none: []
        // The corrector writes no `s` after an `a`.
        case .genitive: written.hasSuffix("s") && !written.hasSuffix("as") ? [stem] : []
        case .any: Ending.bases(of: written)
        }
      let known = entries.first { !$0.mayHaveEnding && ($0.term == written || bases.contains($0.term)) }
      if let known { return (known.term, true) }
      switch language.endings {
      case .none:
        // "d'Avignon" has a sound close to Avignon, and the corrector would drop the preposition.
        return (written, !(language.joinsArticles && Self.startsWithVowel(written)))
      case .genitive:
        guard written.hasSuffix("s") else { return (written, true) }
        // Siemens is a name, and Peters may be a form of Peter.
        if knowledge.names.contains(written) { return (written, !knowledge.names.contains(stem)) }
        return bases.first(where: knowledge.names.contains).map { ($0, true) } ?? (written, false)
      case .any:
        guard !knowledge.english.contains(written) else { return (written, true) }
        // Without a dictionary no stem can be listed, because it may be an ordinary word.
        guard language.hasDictionary,
          let base = englishBase(of: written, isEnglish: knowledge.english.contains)
        else { return (written, false) }
        return (base, true)
      }
    }

    private static func startsWithVowel(_ word: String) -> Bool {
      Likeness.plain(word).lowercased().first.map { "aeiouyh".contains($0) } ?? false
    }

    func isRight(_ heard: ArraySlice<Word>, as term: String, written: ArraySlice<Word>) -> Bool {
      let other = written.map(\.original).joined(separator: " ")
      if heard.map(\.lower) == written.map(\.lower) {
        return !isMissingApostrophe(in: heard.map(\.original).joined(), of: other)
      }
      if Self.digits(in: heard) != Self.digits(in: written) { return true }
      if !language.hasDictionary {
        // A capital says nothing in German.
        guard language.code != "de", heard.allSatisfy(Self.isWrittenAsName) else { return true }
      }
      guard heard.count == 1, let word = heard.first?.original else {
        return isPhrase(heard, as: term, written: written)
      }
      return word.dropFirst().contains(where: \.isUppercase) || isOrdinary(word)
        || isForm(word, of: other) || isAnotherName(word, than: other)
        || isAnotherEntry([word], than: term)
        || !language.hasDictionary && !isCertainlyAlike(word, written)
    }

    /// For a text too short to tell its language: whether any may have the word heard, or it is the one that
    /// was written in another form.
    func isKnown(_ replacement: EditedPaste.Replacement) -> Bool {
      guard replacement.heard.count == 1, let word = replacement.heard.first else { return false }
      let other = replacement.written.map(\.original).joined(separator: " ")
      return isOrdinary(word.original) || isAnotherName(word.original, than: other)
        || Self.isWrittenAsName(word) && isForm(word.original, of: other)
    }

    /// Loccitane and L'Occitane
    private func isMissingApostrophe(in heard: String, of written: String) -> Bool {
      let apostrophes: Set<Character> = ["'", "\u{2019}"]
      return !isOrdinary(heard) && !heard.contains(where: apostrophes.contains)
        && written.split(whereSeparator: apostrophes.contains).dropFirst().contains {
          $0.first?.isUppercase == true
        }
    }

    /// The speech model took it for a name too.
    private static func isWrittenAsName(_ word: Word) -> Bool {
      !word.startsSentence && word.original.first?.isUppercase == true
    }

    /// Whether the two differ only in what can be an ending: Trellossa and Trellolla, but not Havířof and
    /// Havířov.
    private func isForm(_ heard: String, of written: String) -> Bool {
      let (word, other) = (Likeness.latin(heard.lowercased()), Likeness.latin(written.lowercased()))
      switch language.endings {
      case .none: return false
      case .genitive: return word + "s" == other || other + "s" == word
      case .any:
        guard Likeness.isLatin(heard) == Likeness.isLatin(written) else { return false }
        let stem = word.commonPrefix(with: other).count
        let ends = [word, other].map { String($0.dropFirst(stem)) }
        let shared = String(ends[0].reversed()).commonPrefix(with: String(ends[1].reversed())).count
        guard stem * 5 >= max(word.count, other.count) * 3, shared < 2 else { return false }
        return !Likeness.haveLikeConsonants(ends[0], ends[1])
          && Likeness.distance(word, other)?.halfSteps != 0
      }
    }

    /// Whether the word heard is a name that a dictionary knows, alone or with an ending that was not written.
    private func isAnotherName(_ word: String, than other: String) -> Bool {
      // In place of a name with an ending a person writes another with one.
      let isBase = knowledge.commonNames.contains(other)
      let other = Likeness.plain(other).lowercased()
      if [word, Likeness.plain(word)].contains(where: knowledge.names.contains),
        Likeness.plain(word).lowercased() != other
      {
        return true
      }
      guard !isBase, language.endings == .any || !language.hasDictionary else { return false }
      return Self.stems(of: word).contains {
        knowledge.commonNames.contains($0) && !other.hasPrefix(Likeness.plain($0).lowercased())
      }
    }

    /// The word without what may be its ending, and the same in plain Latin letters: Ilonával may be Ilona, and
    /// Іриною may be Irina.
    private static func stems(of word: String) -> Set<String> {
      let short = (1...longestEnding).map { word.dropLast($0) }.filter { $0.count >= shortestName }
      let stems = [word] + short.flatMap { [String($0), $0 + "a"] }
      return Set(stems + stems.map(Likeness.plain))
    }

    /// Without a dictionary, two names with a close sound are often two people or towns.
    private func isCertainlyAlike(_ word: String, _ written: ArraySlice<Word>) -> Bool {
      let other = written.map(\.original).joined()
      // Докер and Docker, Ютуб and YouTube, "slakul" and "Slack-ul"
      if Likeness.isLatin(word) != Likeness.isLatin(written.first?.original ?? "")
        || other.dropFirst().contains(where: \.isUppercase)
        || written.count == 2 && written.last?.original.first?.isLowercase == true
      {
        return true
      }
      guard let (halfSteps, sounds) = Likeness.distance(word, other) else { return false }
      let isKnown = knowledge.names.contains(other)
      if sounds < Self.fewestSounds { return isKnown && halfSteps == 0 }
      return halfSteps <= (isKnown ? sounds / 3 : sounds / Self.fewestSounds)
    }
  }
#endif
