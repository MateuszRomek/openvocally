/// One word of a transcript, with what the corrector needs to know about its surroundings.
struct Word {
  let range: Range<String.Index>
  let original: String
  /// Lowercase, without apostrophes.
  let lower: String
  let startsSentence: Bool
  /// Part of a path, an address or code on that side, such as `github` in `github.com/me`.
  let isGluedBefore: Bool
  let isGluedAfter: Bool
  let gap: Gap

  /// What stands between this word and the next one.
  enum Gap {
    case space
    case hyphen
    case dot
    /// A comma, a new line, the end of the text and everything else a term cannot span.
    case barrier
  }

  static func words(in text: Substring) -> [Word] {
    let ranges = wordRanges(in: text)
    return ranges.indices.map { index in
      let range = ranges[index]
      let start = index == 0 ? text.startIndex : ranges[index - 1].upperBound
      let isLast = index == ranges.count - 1
      let end = isLast ? text.endIndex : ranges[index + 1].lowerBound
      let before = text[start..<range.lowerBound]
      let after = text[range.upperBound..<end]
      let original = String(text[range])
      let joinsPrevious = index > 0 && !before.contains(where: \.isWhitespace)
      let joinsNext = !isLast && !after.contains(where: \.isWhitespace)
      return Word(
        range: range, original: original, lower: original.lowercased().filter { !apostrophes.contains($0) },
        startsSentence: index == 0
          || before.contains(where: \.isWhitespace) && before.contains { ".?!\n".contains($0) },
        isGluedBefore: before.last.map { sigils.contains($0) || joinsPrevious && glue.contains($0) } ?? false,
        isGluedAfter: after.first.map { trailingSigils.contains($0) || joinsNext && glue.contains($0) }
          ?? false,
        gap: isLast ? .barrier : Gap(after))
    }
  }

  /// `Vercel` for `Vercel's`, or nil when the word is no English contraction. Polish `Claude'a` is not one.
  func withoutContraction(in text: String) -> Word? {
    guard let apostrophe = Self.contraction(in: text[range]) else { return nil }
    let original = String(text[range.lowerBound..<apostrophe])
    return Word(
      range: range.lowerBound..<apostrophe, original: original, lower: original.lowercased(),
      startsSentence: startsSentence, isGluedBefore: isGluedBefore, isGluedAfter: isGluedAfter, gap: gap)
  }

  #if FEATURE_LEARN_FROM_EDITS
    /// The word without its first characters, as a word inside a sentence.
    func dropping(_ count: Int, in text: String) -> Word {
      let range = text.index(range.lowerBound, offsetBy: count)..<range.upperBound
      let original = String(text[range])
      return Word(
        range: range, original: original,
        lower: original.lowercased().filter { !Self.apostrophes.contains($0) }, startsSentence: false,
        isGluedBefore: isGluedBefore, isGluedAfter: isGluedAfter, gap: gap)
    }
  #endif

  /// Where the `'s` of `Vercel's` starts, or the end of another English contraction.
  static func contraction(in word: Substring) -> String.Index? {
    guard let apostrophe = word.lastIndex(where: apostrophes.contains) else { return nil }
    let letters = word[word.index(after: apostrophe)...].lowercased()
    return ["s", "d", "ll", "re", "ve"].contains(letters) ? apostrophe : nil
  }

  private static let apostrophes: Set<Character> = ["'", "\u{2019}"]
  private static let sigils: Set<Character> = ["/", "@", "\\", "#", "_", "$", "~", "`", "<"]
  private static let trailingSigils: Set<Character> = ["/", "\\", "_", "`", "=", "@"]
  private static let glue: Set<Character> = [
    "_", "/", "@", "\\", "#", ":", "=", ".", "$", "~", "`", "<", ">", "+", "&", "%",
  ]

  private static func wordRanges(in text: Substring) -> [Range<String.Index>] {
    func isWord(_ index: String.Index) -> Bool {
      index < text.endIndex && (text[index].isLetter || text[index].isNumber)
    }
    var ranges: [Range<String.Index>] = []
    var index = text.startIndex
    while index < text.endIndex {
      let start = index
      while isWord(index)
        || index > start && index < text.endIndex && apostrophes.contains(text[index])
          && isWord(text.index(after: index))
      {
        index = text.index(after: index)
      }
      if index > start {
        ranges.append(start..<index)
      } else {
        index = text.index(after: index)
      }
    }
    return ranges
  }
}

extension Word.Gap {
  fileprivate init(_ between: Substring) {
    self =
      switch between {
      case " ": .space
      case "-": .hyphen
      case ".": .dot
      default: .barrier
      }
  }
}
