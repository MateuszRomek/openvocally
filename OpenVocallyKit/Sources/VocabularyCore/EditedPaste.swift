#if FEATURE_LEARN_FROM_EDITS
  import Foundation

  /// A text field that got a paste, and the same field once the person stopped editing it. Finds the small
  /// replacements in the paste that sound like the words they replaced.
  public struct EditedPaste: Sendable {
    /// Neighboring words of the paste and what stands in their place now.
    struct Replacement {
      let heard: ArraySlice<Word>
      let written: ArraySlice<Word>

      /// The words that fix those heard, without the person's own beside them.
      fileprivate var fix: Replacement? {
        guard 1...VocabularyIndex.longestSpan ~= heard.count else { return nil }
        // With no more words than those heard, it may be another message in their place.
        let parts = written.count > heard.count ? [heard.count, 1] : []
        return (parts.flatMap { [written.prefix($0), written.suffix($0)] } + [written])
          .first {
            $0.count <= VocabularyIndex.longestSpan && !isCut($0) && Likeness.isOneTerm(heard, as: $0)
          }
          .map { Replacement(heard: heard, written: $0) }
      }

      /// Whether `part` of the words written may be half of a name: Open in Open Sea, Node in Node.js.
      private func isCut(_ part: ArraySlice<Word>) -> Bool {
        let (start, end) = (part.startIndex, part.endIndex)
        return [(start - 1, start - 1), (end - 1, end)].contains { left, other in
          guard left >= written.startIndex, other < written.endIndex else { return false }
          let (gap, word) = (written[left].gap, written[other])
          return gap == .space
            ? word.original.first?.isUppercase == true && !word.startsSentence : gap != .barrier
        }
      }
    }

    public let field: String
    public let edited: String
    let pastedWords: [Word]
    let replacements: [Replacement]

    /// More words than this may change beside the fixes before it is a rewrite, and more in a long paste.
    private static let mostOtherWords = 4
    /// A longer part that differs is a rewrite, and comparing it would be slow.
    private static let longestPart = 400

    /// `paste` is where the pasted text stands in `field`, as the field was right after the paste.
    public init(field: String, paste: Range<String.Index>, edited: String) {
      self.field = field
      self.edited = edited
      let old = Word.words(in: field[...])
      let new = Word.words(in: edited[...])
      func isPasted(_ word: Word) -> Bool {
        word.range.lowerBound >= paste.lowerBound && word.range.upperBound <= paste.upperBound
      }
      pastedWords = old.filter(isPasted)
      var found: [Replacement] = []
      var otherWords = 0
      // Words that were only added are the person's own, however many.
      for change in Self.changes(from: old, to: new)
      where !change.heard.isEmpty && change.heard.allSatisfy(isPasted) {
        if let fix = change.fix {
          found.append(fix)
        } else {
          otherWords += change.heard.count + change.written.count
        }
      }
      replacements = otherWords > max(Self.mostOtherWords, pastedWords.count) ? [] : found
    }

    private static func changes(from old: [Word], to new: [Word]) -> [Replacement] {
      let start = zip(old, new).prefix { $0.original == $1.original }.count
      let end = zip(old[start...].reversed(), new[start...].reversed())
        .prefix { $0.original == $1.original }.count
      let oldPart = old[start..<(old.count - end)]
      let newPart = new[start..<(new.count - end)]
      guard oldPart.count <= longestPart, newPart.count <= longestPart else { return [] }
      var removed: Set<Int> = []
      var inserted: Set<Int> = []
      for change in newPart.map(\.original).difference(from: oldPart.map(\.original)) {
        switch change {
        case .remove(let offset, _, _): removed.insert(start + offset)
        case .insert(let offset, _, _): inserted.insert(start + offset)
        }
      }
      var changes: [Replacement] = []
      var oldIndex = start
      var newIndex = start
      while oldIndex < oldPart.endIndex || newIndex < newPart.endIndex {
        let oldStart = oldIndex
        let newStart = newIndex
        while removed.contains(oldIndex) { oldIndex += 1 }
        while inserted.contains(newIndex) { newIndex += 1 }
        if oldStart == oldIndex, newStart == newIndex {
          oldIndex += 1
          newIndex += 1
        } else {
          changes.append(Replacement(heard: old[oldStart..<oldIndex], written: new[newStart..<newIndex]))
        }
      }
      return changes
    }
  }

  /// Whether words could be a mishearing of others. Looser than `Closeness`, because here the person has
  /// already said that one stands for the other.
  enum Likeness {
    /// The most half steps for each sound of the longer side.
    private static let share = 0.7
    private static let shareOfLetterNames = 0.25
    private static let shortest = 3

    /// Several words for several others must sound alike one by one, such as `klod kod` for Claude Code.
    /// A fix beside another changed word may be half of a name.
    static func isOneTerm(_ heard: ArraySlice<Word>, as written: ArraySlice<Word>) -> Bool {
      guard heard.count > 1, written.count > 1 else { return isAlike(heard, written) }
      return heard.count == written.count
        && zip(heard.indices, written.indices).allSatisfy {
          written[$1].original.first?.isUppercase == true && isAlike(heard[$0...$0], written[$1...$1])
        }
        && !(heard.dropLast() + written.dropLast()).contains { $0.gap != .space }
    }

    private static func isAlike(_ heard: ArraySlice<Word>, _ written: ArraySlice<Word>) -> Bool {
      for side in [heard, written] {
        guard VocabularyIndex.canBeHeard(Array(side)) else { return false }
        if side.count > 1,
          [side.first, side.last].contains(where: { FunctionWords.edges.contains($0?.lower ?? "") })
        {
          return false
        }
      }
      // "Tanstack QR" for TanStack: one of the words is the term already.
      if heard.count > 1, written.count == 1, heard.contains(where: { $0.lower == written.first?.lower }) {
        return false
      }
      if spells(heard, written) { return true }
      let key = sound(heard.map(\.lower).joined())
      let other = sound(written.map(withoutSilentE).joined())
      return min(key.count, other.count) >= shortest && isClose(key, other, share: share)
    }

    /// Whether a name has almost the same sound as the word heard, or a Latin one was heard in Greek or
    /// Cyrillic letters. There, a changed word is mostly the same one in another case. Not when letters were
    /// only added: Német is an ordinary word, and Németh is a name.
    static func isAlmostSame(_ heard: String, _ written: String) -> Bool {
      guard isLatin(heard), isLatin(written) else { return isLatin(written) }
      return !written.difference(from: heard).removals.isEmpty && written.count > 4
        && isClose(sound(heard), sound(written), share: 1 / 6)
    }

    /// The word in plain Latin letters, without what may be its ending.
    static func stems(of word: String) -> [String] {
      let word = latin(word).folding(options: .diacriticInsensitive, locale: nil)
      return (0...Ending.longest).map { String(word.dropLast($0)) }.filter { $0.count > 3 }
    }

    /// Whether the two differ in what may be their ending, and not only in its spelling or last consonant.
    static func areForms(_ word: String, _ other: String) -> Bool {
      let endsWithVowel = [word, other].contains { "aeiouy".contains(stems(of: $0).first?.last ?? "a") }
      let stem = word.lowercased().commonPrefix(with: other.lowercased())
      return stem.count * 5 >= max(word.count, other.count) * 3
        && !isClose(sound(word), sound(other), share: endsWithVowel ? 0 : 1 / 5)
    }

    /// Whether the word starts in Latin letters, as GitHub-у does.
    private static func isLatin(_ word: String) -> Bool { latin(String(word.prefix(1))) == word.prefix(1) }

    /// Greek and Cyrillic words in Latin letters.
    private static func latin(_ word: String) -> String {
      guard word.unicodeScalars.contains(where: { "\u{370}"..."\u{52F}" ~= $0 }) else { return word }
      return (word.applyingTransform(.toLatin, reverse: false) ?? word).filter { !"ʹʺ".contains($0) }
    }

    private static func sound(_ word: String) -> SoundKey {
      SoundKey(latin(word).lowercased().map { respellings[$0] ?? String($0) }.joined())
    }

    /// Letters that have another sound than without their mark, in Polish letters.
    private static let respellings: [Character: String] = [
      "č": "ć", "š": "ś", "ș": "ś", "ş": "ś", "ž": "ż", "ř": "ż", "ě": "ie",
    ]

    private static func isClose(_ key: SoundKey, _ other: SoundKey, share: Double) -> Bool {
      let length = max(key.count, other.count)
      guard key.isComplete, other.isComplete, length < SoundKey.longest else { return false }
      var row = [Int](repeating: 0, count: SoundKey.longest + 1)
      return key.distance(to: other, limit: Int(share * Double(length)), row: &row) != nil
    }

    /// The `e` of Supabase'a has no sound, and the `c` of Face'a stays soft.
    private static func withoutSilentE(_ word: Word) -> String {
      word.original.lowercased().replacing("\u{2019}", with: "'").replacing("ce'", with: "s")
        .replacing("e'", with: "").replacing("'", with: "")
    }

    /// Whether the words heard are the English names of an acronym's letters: `dżej dablju ti` for JWT.
    static func spells(_ heard: ArraySlice<Word>, _ written: ArraySlice<Word>) -> Bool {
      guard written.count == 1, let acronym = written.first?.original, 2...5 ~= acronym.count else {
        return false
      }
      let names = acronym.compactMap { letterNames[$0] }
      return names.count == acronym.count
        && isClose(
          SoundKey(heard.map(\.lower).joined()), SoundKey(names.joined()), share: shareOfLetterNames)
    }

    /// Spelled as Polish speech models write them.
    private static let letterNames: [Character: String] = [
      "A": "ej", "B": "bi", "C": "si", "D": "di", "E": "i", "F": "ef", "G": "dżi", "H": "ejcz", "I": "aj",
      "J": "dżej", "K": "kej", "L": "el", "M": "em", "N": "en", "O": "oł", "P": "pi", "Q": "kju", "R": "ar",
      "S": "es", "T": "ti", "U": "ju", "V": "wi", "W": "dablju", "X": "eks", "Y": "łaj", "Z": "zi",
    ]
  }
#endif
