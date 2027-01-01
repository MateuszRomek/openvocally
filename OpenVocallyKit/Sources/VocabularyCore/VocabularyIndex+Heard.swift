extension VocabularyIndex {
  /// Longer than any four words, so selecting a whole transcript costs nothing.
  private static let longestSelection = 200

  /// The words that `selection` touches, when a term can be heard as them: at most four, with nothing
  /// between them that a term cannot span. Leaves out the punctuation around them and an English
  /// `'s` at the end, which a correction keeps. Nil for a part of a path, an address or code, which it
  /// leaves alone.
  public static func wrongSpelling(
    in text: String, touching selection: Range<String.Index>
  ) -> Range<String.Index>? {
    guard !selection.isEmpty, text[selection].utf8.count <= longestSelection else { return nil }
    let start = text[..<selection.lowerBound].lastIndex(where: \.isWhitespace) ?? text.startIndex
    let end = text[selection.upperBound...].firstIndex(where: \.isWhitespace) ?? text.endIndex
    let words = Word.words(in: text[start..<end]).filter { $0.range.overlaps(selection) }
    guard let first = words.first, let last = words.last, words.count <= longestSpan,
      canBeHeard(words)
    else { return nil }
    let heard = first.range.lowerBound..<(last.withoutContraction(in: text) ?? last).range.upperBound
    return problem(with: String(text[heard])) == nil ? heard : nil
  }

  /// `heard` with the end of `term` in place of the ending it shares with `written`, so that the term can
  /// take any ending: `tajlwind` for "tajlwinda", which a person wrote as Tailwinda. Longest ending first, and
  /// `heard` itself last.
  public static func wrongSpellings(heard: String, writtenAs written: String, for term: String) -> [String] {
    (1...Ending.longest).reversed().compactMap { length -> String? in
      let ending = written.suffix(length)
      let stem = written.dropLast(length).filter { !"'\u{2019}".contains($0) }
      guard Ending.all.contains(String(ending)), heard.hasSuffix(ending), term.hasPrefix(stem) else {
        return nil
      }
      let spelling = String(heard.dropLast(length) + term.dropFirst(stem.count))
      return spelling == heard ? nil : spelling
    } + [heard]
  }

  /// Whether `spelling` is `term` with another ending, such as `git hubie` for GitHub. As a wrong spelling it
  /// would change that form wherever it is right.
  public static func isOtherForm(_ spelling: String, of term: String) -> Bool {
    let spelling = letters(of: spelling)
    let term = letters(of: term)
    return spelling != term
      && !Ending.bases(of: spelling).union([spelling]).isDisjoint(with: Ending.bases(of: term).union([term]))
  }
}
