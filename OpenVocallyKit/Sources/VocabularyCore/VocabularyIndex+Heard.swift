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
}
