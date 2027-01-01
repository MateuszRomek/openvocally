#if FEATURE_LEARN_FROM_EDITS
  /// A word that an edit suggests for the vocabulary.
  public struct LearnedWord: Sendable, Equatable {
    /// Where the words heard stand in the field.
    public let range: Range<String.Index>
    /// What the person wrote there.
    public let written: String
    /// The base form of `written`, or `written` itself when the base form is uncertain.
    public let term: String
  }

  extension EditedPaste {
    /// In field order, each once.
    public func learnedWords(
      knowing vocabulary: Vocabulary, asking dictionary: any WordDictionary, patience: Duration
    ) async -> [LearnedWord] {
      guard !replacements.isEmpty else { return [] }
      let questions = replacements.reduce(into: Set<WordQuestion>()) { questions, replacement in
        for word in replacement.heard + replacement.written {
          for form in Ending.forms(of: word.original) {
            questions.formUnion([
              WordQuestion(form), WordQuestion(form.lowercased()), WordQuestion(form, in: .notEnglish),
              WordQuestion(form.lowercased(), in: .polish), WordQuestion(form.lowercased(), in: .notEnglish),
            ])
          }
        }
      }
      let text = pastedWords.map(\.original).joined(separator: " ")
      let rule = LearningRule(
        paste: self, terms: vocabulary.entries.map(\.term), isPolish: FunctionWords.isPolish(pastedWords),
        ordinary: await dictionary.ordinary(among: questions, in: text, patience: patience))
      return replacements.reduce(into: []) { words, replacement in
        guard let word = rule.word(for: replacement), !words.contains(where: { $0.term == word.term }) else {
          return
        }
        words.append(word)
      }
    }
  }

  private struct LearningRule {
    let paste: EditedPaste
    /// The user's terms.
    let terms: [String]
    let isPolish: Bool
    let ordinary: Set<WordQuestion>

    func word(for replacement: EditedPaste.Replacement) -> LearnedWord? {
      guard let heard = Self.range(of: replacement.heard), let place = Self.range(of: replacement.written),
        let range = VocabularyIndex.wrongSpelling(in: paste.field, touching: heard)
      else { return nil }
      var written = paste.edited[place]
      // The `'s` after both stays in the text.
      if let end = Word.contraction(in: written) { written = written[..<end] }
      let term = term(for: String(written))
      let polishLead = FunctionWords.polishLead(in: sentence(at: heard.lowerBound))
      guard isName(replacement.written),
        ![String(written), term].contains(where: { isOrdinary($0, polishLead: polishLead) }),
        !isRight(replacement.heard, as: term, written: replacement.written)
      else { return nil }
      return LearnedWord(range: range, written: String(written), term: term)
    }

    private static func range(of words: ArraySlice<Word>) -> Range<String.Index>? {
      guard let first = words.first, let last = words.last else { return nil }
      return first.range.lowerBound..<last.range.upperBound
    }

    private func isOrdinary(_ word: String) -> Bool {
      ordinary.contains(WordQuestion(word)) || ordinary.contains(WordQuestion(word.lowercased()))
    }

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
      guard first.original.first?.isUppercase == true else { return false }
      return !first.startsSentence
        || words.allSatisfy { ordinary.contains(WordQuestion($0.original)) }
          && !words.allSatisfy { ordinary.contains(WordQuestion($0.lower)) }
    }

    /// Whether each word of `phrase` is ordinary in its sentence's language, such as "Pana Prezydenta". Saved,
    /// it would get its capitals in every later dictation.
    private func isOrdinary(_ phrase: String, polishLead: Int) -> Bool {
      Word.words(in: phrase[...]).allSatisfy { word in
        let word = word.original.lowercased()
        if polishLead > 0 { return ordinary.contains(WordQuestion(word, in: .polish)) }
        return polishLead < 0 ? isEnglish(word) : ordinary.contains(WordQuestion(word))
      }
    }

    private func sentence(at place: String.Index) -> ArraySlice<Word> {
      let words = paste.pastedWords
      let next = words.firstIndex { $0.startsSentence && $0.range.lowerBound > place } ?? words.endIndex
      return words[(words[..<next].lastIndex(where: \.startsSentence) ?? 0)..<next]
    }

    /// The dictionaries know these with a capital only, as they do Figma.
    private static let calendar: Set<String> = [
      "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february",
      "april", "june", "july", "august", "september", "october", "november", "december",
    ]

    private func term(for written: String) -> String {
      let bases = Ending.bases(of: written)
      if let term = terms.first(where: { $0 == written || bases.contains($0) }) { return term }
      if let base = Ending.certainBase(of: written) { return base }
      guard isPolish, !isEnglish(written) else { return written }
      let known = bases.filter(isEnglish)
      // Prismie may be a form of Prisma, and prism is an ordinary word.
      guard known.count == 1, let base = known.first, !ordinary.contains(WordQuestion(base.lowercased()))
      else { return written }
      return base
    }

    // MARK: What was heard

    /// Whether the words heard may have been meant: they are ordinary, another name, or the same name in
    /// another form or case.
    private func isRight(_ heard: ArraySlice<Word>, as term: String, written: ArraySlice<Word>) -> Bool {
      if heard.map(\.lower) == written.map(\.lower) { return true }
      // Vitest 2 and Vitest 3, Qwen and Qwen3
      if Self.digits(in: heard) != Self.digits(in: written) { return true }
      guard heard.count == 1, let word = heard.first?.original else {
        // "em si pi" are words to the Polish dictionary.
        if heard.count > 2, Likeness.spells(heard, written) { return false }
        // "super base" is no phrase, but "use state", "to już", "New York" and "cloud code" are.
        return heard.allSatisfy { isOrdinary($0.original) }
          && (written.count > 1 || heard.first?.original.first?.isUppercase == true
            || VocabularyIndex.isSame(heard.map(\.original).joined(), as: term)
            || heard.contains { $0.lower.count < 3 || FunctionWords.contains($0.lower) })
      }
      let forms = Ending.forms(of: word)
      let other = written.map(\.original).joined(separator: " ")
      // The model writes a name that it knows with its inner capitals.
      return word.dropFirst().contains(where: \.isUppercase) || forms.contains(where: isOrdinary)
        || Ending.isSameName(word, as: other) || Ending.isSameName(word, as: term)
        // Vitest and Vite
        || word.lowercased().hasPrefix(other.lowercased())
        || terms.contains { name in
          name != term && forms.contains { VocabularyIndex.isSame($0, as: name) }
        }
    }

    private static func digits(in words: ArraySlice<Word>) -> String {
      words.map(\.lower).joined().filter(\.isNumber)
    }
  }
#endif
