#if FEATURE_LEARN_FROM_EDITS
  /// A word that an edit suggests for the vocabulary.
  public struct LearnedWord: Sendable, Equatable {
    /// Where the words heard stand in the field.
    public let range: Range<String.Index>
    /// What the person wrote there.
    public let written: String
    /// Where `written` stands in the edited field.
    public let place: Range<String.Index>
    /// The base form of `written`, or `written` itself when the base form is uncertain.
    public let term: String
    public let isBaseCertain: Bool
  }

  extension EditedPaste {
    /// In field order, each once.
    public func learnedWords(
      knowing vocabulary: Vocabulary, asking dictionary: any WordDictionary, patience: Duration
    ) async -> [LearnedWord] {
      guard !replacements.isEmpty else { return [] }
      let questions = replacements.reduce(into: Set<WordQuestion>()) { questions, replacement in
        for word in replacement.heard + replacement.written {
          let stems = Likeness.stems(of: word.original) + [Self.compound(with: word)]
          for form in Ending.forms(of: word.original).union(stems) {
            questions.formUnion([
              WordQuestion(form), WordQuestion(form.lowercased()), WordQuestion(form, in: .notEnglish),
            ])
          }
        }
      }
      let text = pastedWords.map(\.original).joined(separator: " ")
      let language = await dictionary.otherLanguage(of: text)
      let ordinary =
        if let language {
          await dictionary.ordinary(among: questions, in: language, patience: patience)
        } else {
          await dictionary.ordinary(among: questions, in: text, patience: patience)
        }
      let rule = LearningRule(
        paste: self, entries: vocabulary.entries, language: language,
        hasEndings: language?.hasEndings ?? FunctionWords.isPolish(pastedWords), ordinary: ordinary)
      return replacements.reduce(into: []) { words, replacement in
        guard let word = rule.word(for: replacement), !words.contains(where: { $0.term == word.term }) else {
          return
        }
        words.append(word)
      }
    }

    /// Every German noun has a capital as names do, and can end a compound: Haupttermin.
    fileprivate static func compound(with word: Word) -> String { "Haupt" + word.lower }
  }

  private struct LearningRule {
    let paste: EditedPaste
    /// The user's words.
    let entries: [Vocabulary.Entry]
    let language: OtherLanguage?
    /// Names change at their end in the text's language.
    let hasEndings: Bool
    let ordinary: Set<WordQuestion>

    func word(for replacement: EditedPaste.Replacement) -> LearnedWord? {
      guard let heard = Self.range(of: replacement.heard), let place = Self.range(of: replacement.written),
        let words = VocabularyIndex.wrongSpelling(in: paste.field, touching: heard)
      else { return nil }
      let range = max(words.lowerBound, heard.lowerBound)..<words.upperBound
      let whole = paste.edited[place]
      let name = Word.contraction(in: whole).map { whole[..<$0] } ?? whole
      // The `'s` after both stays in the text.
      let written = range.upperBound < heard.upperBound ? name : whole
      let (term, isBaseCertain) = term(for: String(name))
      guard isName(replacement.written), !isRight(replacement.heard, as: term, written: replacement.written)
      else { return nil }
      // With a certain Ansa the corrector would take "dell'Ansa" for a mishearing of it.
      return LearnedWord(
        range: range, written: String(written), place: written.startIndex..<written.endIndex, term: term,
        isBaseCertain: isBaseCertain && range == words)
    }

    private static func range(of words: ArraySlice<Word>) -> Range<String.Index>? {
      guard let first = words.first, let last = words.last else { return nil }
      return first.range.lowerBound..<last.range.upperBound
    }

    private func isOrdinary(_ word: String) -> Bool {
      ordinary.contains(WordQuestion(word)) || ordinary.contains(WordQuestion(word.lowercased()))
    }

    private var hasDictionary: Bool { language?.dictionaries.isEmpty != true }

    private func isEnglish(_ word: String) -> Bool {
      !ordinary.contains(WordQuestion(word, in: .notEnglish))
    }

    // MARK: What was written

    /// Nothing tells metformin from a typo in an ordinary word, so a name needs a capital. At the start of
    /// a sentence every word has one.
    private func isName(_ words: ArraySlice<Word>) -> Bool {
      guard let first = words.first, let last = words.last, !Self.calendar.contains(last.lower) else {
        return false
      }
      // C++ is a name that the words alone are not.
      if let next = paste.edited[last.range.upperBound...].first, "+#".contains(next) { return false }
      if words.contains(where: { $0.original.dropFirst().contains(where: \.isUppercase) }) { return true }
      if language?.code == "de", ordinary.contains(WordQuestion(EditedPaste.compound(with: first))) {
        return false
      }
      guard first.original.first?.isUppercase == true else { return false }
      return !first.startsSentence
        || words.allSatisfy { ordinary.contains(WordQuestion($0.original)) }
          && !words.allSatisfy { ordinary.contains(WordQuestion($0.lower)) }
    }

    /// The dictionaries know these with a capital only, as they do Figma.
    private static let calendar: Set<String> = [
      "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february",
      "april", "june", "july", "august", "september", "october", "november", "december",
    ]

    private func term(for written: String) -> (String, isBaseCertain: Bool) {
      let bases = Ending.bases(of: written)
      let known = entries.first { !$0.mayHaveEnding && ($0.term == written || bases.contains($0.term)) }
      if let known { return (known.term, true) }
      if let base = Ending.certainBase(of: written) { return (base, true) }
      // Both German and Hungarian can add to Trello: "Trellos", "Trello-ban".
      if language != nil, written.hasSuffix("s") && !isEnglish(written) || written.contains("-") {
        return (written, false)
      }
      guard hasEndings, !isEnglish(written) else { return (written, true) }
      let english = bases.filter(isEnglish)
      // Prismie may be a form of Prisma, and prism is an ordinary word.
      guard hasDictionary, english.count == 1, let base = english.first,
        !ordinary.contains(WordQuestion(base.lowercased()))
      else { return (written, false) }
      return (base, true)
    }

    // MARK: What was heard

    /// Whether the words heard may have been meant: they are ordinary, another name, or the same name in
    /// another form or case.
    private func isRight(_ heard: ArraySlice<Word>, as term: String, written: ArraySlice<Word>) -> Bool {
      if heard.map(\.lower) == written.map(\.lower) { return true }
      // Vitest 2 and Vitest 3, Qwen and Qwen3
      if Self.digits(in: heard) != Self.digits(in: written) { return true }
      // Without a dictionary nothing tells an ordinary word from a misheard name. So the speech model must
      // have taken it for a name too, and for one that sounds almost the same.
      if !hasDictionary {
        guard heard.allSatisfy({ !$0.startsSentence && $0.original.first?.isUppercase == true }),
          Likeness.isAlmostSame(heard.map(\.original).joined(), written.map(\.original).joined())
        else { return true }
      }
      guard heard.count == 1, let word = heard.first?.original else {
        // "em si pi" are words to the Polish dictionary.
        if heard.count > 2, Likeness.spells(heard, written) { return false }
        // "super base" is no phrase, but "use state", "to już", "New York" and "cloud code" are.
        return heard.allSatisfy { isOrdinary($0.original) }
          && (written.count > 1 || heard.first?.original.first?.isUppercase == true
            || VocabularyIndex.isSame(heard.map(\.original).joined(), as: term)
            || heard.contains { $0.lower.count < 3 || FunctionWords.contains($0.lower) })
      }
      let forms =
        language == nil ? Ending.forms(of: word) : Set(hasDictionary ? [word] : Likeness.stems(of: word))
      let other = written.map(\.original).joined(separator: " ")
      let areForms =
        if let language {
          language.hasEndings && Likeness.areForms(word, other)
        } else {
          Ending.isSameName(word, as: other) || Ending.isSameName(word, as: term)
            // Vitest and Vite
            || word.lowercased().hasPrefix(other.lowercased())
        }
      // The model writes a name that it knows with its inner capitals.
      return areForms || word.dropFirst().contains(where: \.isUppercase) || forms.contains(where: isOrdinary)
        || entries.contains { entry in
          entry.term != term && forms.contains { VocabularyIndex.isSame($0, as: entry.term) }
        }
    }

    private static func digits(in words: ArraySlice<Word>) -> String {
      words.map(\.lower).joined().filter(\.isNumber)
    }
  }
#endif
