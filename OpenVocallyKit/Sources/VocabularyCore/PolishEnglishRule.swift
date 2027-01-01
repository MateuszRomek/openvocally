#if FEATURE_LEARN_FROM_EDITS
  /// The rule for a text in Polish, English or both.
  struct PolishEnglishRule: LearningRule {
    let paste: EditedPaste
    let entries: [Vocabulary.Entry]
    let isPolish: Bool
    let ordinary: Set<WordQuestion>

    static func questions(about replacements: [EditedPaste.Replacement]) -> Set<WordQuestion> {
      replacements.reduce(into: []) { questions, replacement in
        for word in replacement.heard + replacement.written {
          for form in Ending.forms(of: word.original) {
            questions.formUnion([
              WordQuestion(form), WordQuestion(form.lowercased()), WordQuestion(form, in: .notEnglish),
            ])
          }
        }
      }
    }

    func isOrdinary(_ word: String) -> Bool {
      ordinary.contains(WordQuestion(word)) || ordinary.contains(WordQuestion(word.lowercased()))
    }

    private func isEnglish(_ word: String) -> Bool {
      !ordinary.contains(WordQuestion(word, in: .notEnglish))
    }

    /// Nothing tells metformin from a typo in an ordinary word, so a name needs a capital. At the start of
    /// a sentence every word has one.
    func isName(_ words: ArraySlice<Word>) -> Bool {
      guard let first = words.first, let last = words.last, !Self.calendar.contains(last.lower) else {
        return false
      }
      if words.contains(where: { $0.original.dropFirst().contains(where: \.isUppercase) }) { return true }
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

    func term(for written: String) -> (String, isBaseCertain: Bool) {
      let bases = Ending.bases(of: written)
      let known = entries.first { !$0.mayHaveEnding && ($0.term == written || bases.contains($0.term)) }
      if let known { return (known.term, true) }
      if let base = Ending.certainBase(of: written) { return (base, true) }
      guard isPolish, !isEnglish(written) else { return (written, true) }
      return englishBase(of: written, isEnglish: isEnglish).map { ($0, true) } ?? (written, false)
    }

    func isRight(_ heard: ArraySlice<Word>, as term: String, written: ArraySlice<Word>) -> Bool {
      if heard.map(\.lower) == written.map(\.lower) { return true }
      // Vitest 2 and Vitest 3, Qwen and Qwen3
      if Self.digits(in: heard) != Self.digits(in: written) { return true }
      guard heard.count == 1, let word = heard.first?.original else {
        return isPhrase(heard, as: term, written: written)
      }
      let forms = Ending.forms(of: word)
      let other = written.map(\.original).joined(separator: " ")
      // The model writes a name that it knows with its inner capitals.
      return word.dropFirst().contains(where: \.isUppercase) || forms.contains(where: isOrdinary)
        || Ending.isSameName(word, as: other) || Ending.isSameName(word, as: term)
        // Vitest and Vite
        || word.lowercased().hasPrefix(other.lowercased()) || isAnotherEntry(forms, than: term)
    }
  }
#endif
