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
      let text = pastedWords.map(\.original).joined(separator: " ")
      var replacements = replacements
      if let language = await dictionary.otherLanguage(of: text) {
        if language.joinsArticles { replacements = replacements.map(withoutElision) }
        let knowledge = await dictionary.knowledge(
          of: OtherLanguageRule.questions(about: replacements), in: language, patience: patience)
        let rule = OtherLanguageRule(
          paste: self, entries: vocabulary.entries, language: language, knowledge: knowledge)
        if language.isCertain { return words(in: replacements, by: rule) }
        replacements.removeAll(where: rule.isKnown)
      }
      let ordinary = await dictionary.ordinary(
        among: PolishEnglishRule.questions(about: replacements), in: text, patience: patience)
      return words(
        in: replacements,
        by: PolishEnglishRule(
          paste: self, entries: vocabulary.entries, isPolish: FunctionWords.isPolish(pastedWords),
          ordinary: ordinary))
    }

    private func words(in replacements: [Replacement], by rule: some LearningRule) -> [LearnedWord] {
      replacements.reduce(into: []) { words, replacement in
        guard let word = rule.word(for: replacement), !words.contains(where: { $0.term == word.term }) else {
          return
        }
        words.append(word)
      }
    }
  }

  /// Judges the replacements of a paste in one kind of language.
  protocol LearningRule {
    var paste: EditedPaste { get }
    /// The user's words.
    var entries: [Vocabulary.Entry] { get }

    func isOrdinary(_ word: String) -> Bool
    func isName(_ words: ArraySlice<Word>) -> Bool
    func term(for written: String) -> (String, isBaseCertain: Bool)
    /// Whether the words heard may have been meant: they are ordinary, another name, or the same name in
    /// another form or case.
    func isRight(_ heard: ArraySlice<Word>, as term: String, written: ArraySlice<Word>) -> Bool
  }

  extension LearningRule {
    fileprivate func word(for replacement: EditedPaste.Replacement) -> LearnedWord? {
      guard let heard = Self.range(of: replacement.heard), let place = Self.range(of: replacement.written),
        let range = replacement.isElided
          ? heard : VocabularyIndex.wrongSpelling(in: paste.field, touching: heard)
      else { return nil }
      let whole = paste.edited[place]
      let name = Word.contraction(in: whole).map { whole[..<$0] } ?? whole
      // The `'s` after both stays in the text.
      let written = range.upperBound < heard.upperBound ? name : whole
      let (term, isBaseCertain) = term(for: String(name))
      guard isName(replacement.written), !isPartOfSymbol(replacement.written),
        !isRight(replacement.heard, as: term, written: replacement.written)
      else { return nil }
      return LearnedWord(
        range: range, written: String(written), place: written.startIndex..<written.endIndex, term: term,
        isBaseCertain: isBaseCertain)
    }

    private static func range(of words: ArraySlice<Word>) -> Range<String.Index>? {
      guard let first = words.first, let last = words.last else { return nil }
      return first.range.lowerBound..<last.range.upperBound
    }

    /// C++ is a name that the words alone are not.
    private func isPartOfSymbol(_ words: ArraySlice<Word>) -> Bool {
      words.last.flatMap { paste.edited[$0.range.upperBound...].first }.map { "+#".contains($0) } ?? false
    }

    /// Whether several words heard are a phrase, and not one misheard name.
    func isPhrase(_ heard: ArraySlice<Word>, as term: String, written: ArraySlice<Word>) -> Bool {
      // "em si pi" are words to the Polish dictionary.
      if heard.count > 2, Likeness.spells(heard, written) { return false }
      // "super base" is no phrase, but "use state", "to już", "New York" and "cloud code" are.
      return heard.allSatisfy { isOrdinary($0.original) }
        && (written.count > 1 || heard.first?.original.first?.isUppercase == true
          || VocabularyIndex.isSame(heard.map(\.original).joined(), as: term)
          || heard.contains { $0.lower.count < 3 || FunctionWords.contains($0.lower) })
    }

    func isAnotherEntry(_ heard: Set<String>, than term: String) -> Bool {
      entries.contains { entry in
        entry.term != term && heard.contains { VocabularyIndex.isSame($0, as: entry.term) }
      }
    }

    static func digits(in words: ArraySlice<Word>) -> String {
      words.map(\.lower).joined().filter(\.isNumber)
    }

    /// The one English name that `written` can be with an ending. Prismie may be a form of Prisma, and prism
    /// is an ordinary word.
    func englishBase(of written: String, isEnglish: (String) -> Bool) -> String? {
      let english = Ending.bases(of: written).filter(isEnglish)
      guard english.count == 1, let base = english.first, !isOrdinary(base.lowercased()) else { return nil }
      return base
    }
  }
#endif
