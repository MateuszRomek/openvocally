#if FEATURE_LEARN_FROM_EDITS
  import Foundation

  /// A text field that got a paste, and the same field once the person stopped editing it. Finds the small
  /// replacements in the paste that sound like the words they replaced.
  public struct EditedPaste: Sendable {
    /// Neighboring words of the paste and what stands in their place now.
    struct Replacement {
      let heard: ArraySlice<Word>
      let written: ArraySlice<Word>
      /// Both words lost what stands before their apostrophe.
      var isElided = false

      fileprivate var isSmall: Bool {
        1...VocabularyIndex.longestSpan ~= heard.count && 1...VocabularyIndex.longestSpan ~= written.count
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
      for change in Self.changes(from: old, to: new) where change.heard.allSatisfy(isPasted) {
        if change.isSmall, Likeness.isOneTerm(change.heard, as: change.written) {
          found.append(change)
        } else {
          otherWords += change.heard.count + change.written.count
        }
      }
      replacements = otherWords > max(Self.mostOtherWords, pastedWords.count) ? [] : found
    }

    /// The replacement of Anza by Ansa for that of "dell'Anza" by "dell'Ansa".
    func withoutElision(_ replacement: Replacement) -> Replacement {
      guard replacement.heard.count == 1, replacement.written.count == 1,
        let heard = replacement.heard.first, let written = replacement.written.first,
        let apostrophe = written.original.firstIndex(where: { "'\u{2019}".contains($0) })
      else { return replacement }
      let article = written.original[...apostrophe]
      guard written.original.dropFirst(article.count).first?.isUppercase == true,
        heard.original.hasPrefix(article), heard.original.count > article.count,
        written.startsSentence || article.first?.isLowercase == true
      else { return replacement }
      return Replacement(
        heard: [heard.dropping(article.count, in: field)],
        written: [written.dropping(article.count, in: edited)], isElided: true)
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
      let key = SoundKey(respelled(heard.map(\.lower).joined()))
      let other = SoundKey(respelled(written.map(withoutSilentE).joined()))
      return min(key.count, other.count) >= shortest && isClose(key, other, share: share)
    }

    /// How a written name may be said. In English, Jira starts with a Polish `dż` and Netlify ends with `aj`.
    private static func readings(of word: String) -> [String] {
      [word] + (word.hasPrefix("j") ? ["dż" + word.dropFirst()] : [])
        + (word.hasSuffix("y") ? [word.dropLast() + "aj"] : [])
    }

    /// How far apart the sounds of the word heard and the written one are, and the sounds of the longer one.
    static func distance(_ heard: String, _ written: String) -> (halfSteps: Int, sounds: Int)? {
      let key = SoundKey(respelled(heard.lowercased()))
      var row = [Int](repeating: 0, count: SoundKey.longest + 1)
      return readings(of: written.lowercased()).map { SoundKey(respelled($0)) }.compactMap { other in
        guard key.isComplete, other.isComplete, max(key.count, other.count) < SoundKey.longest else {
          return nil
        }
        return key.distance(to: other, limit: 2 * SoundKey.longest, row: &row)
          .map { ($0, max(key.count, other.count)) }
      }.min { $0.0 < $1.0 }
    }

    /// Whether both have consonants and these are alike: `of` and `ov`, `ejs` and `ase`, but not `ban` and
    /// `ra`. An ending that took the place of another rarely has the same ones.
    static func haveLikeConsonants(_ word: String, _ other: String) -> Bool {
      let consonants = [word, other].map { respelled($0).filter { !"aeiouyj".contains(plain(String($0))) } }
      guard consonants.allSatisfy({ !$0.isEmpty }) else { return false }
      let keys = consonants.map { SoundKey($0).sounds }
      return distance(consonants[0], consonants[1]).map { $0.halfSteps < 2 } ?? false
        || keys[0].contains(keys[1]) || keys[1].contains(keys[0])
    }

    static func isLatin(_ word: String) -> Bool {
      !word.unicodeScalars.contains { "\u{370}"..."\u{52F}" ~= $0 }
    }

    /// The word in letters that `SoundKey` knows, with č as the Polish ć.
    private static func respelled(_ word: String) -> String {
      latin(word).map { respellings[$0] ?? String($0) }.joined()
    }

    /// Greek and Cyrillic words in Latin letters.
    static func latin(_ word: String) -> String {
      guard !isLatin(word) else { return word.precomposedStringWithCanonicalMapping }
      let plain = word.folding(options: .diacriticInsensitive, locale: nil)
      let spoken = plain.map { sounds[$0] ?? String($0) }.joined()
      return (spoken.applyingTransform(.toLatin, reverse: false) ?? spoken)
        .precomposedStringWithCanonicalMapping
    }

    /// Anna for Ánna and Анна.
    static func plain(_ word: String) -> String {
      latin(word).folding(options: .diacriticInsensitive, locale: nil)
    }

    /// Letters whose sound `toLatin` does not give.
    private static let sounds: [Character: String] = [
      "η": "ι", "ω": "ο", "ц": "тс", "ъ": "а", "ь": "", "џ": "дж",
    ]
    private static let respellings: [Character: String] = [
      "č": "ć", "š": "ś", "ș": "ś", "ş": "ś", "ž": "ż", "ř": "ż", "ě": "ie", "ț": "ts", "ţ": "ts",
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
