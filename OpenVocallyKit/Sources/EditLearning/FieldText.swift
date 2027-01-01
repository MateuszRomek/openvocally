#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Foundation
  import VocabularyCore

  /// The text of a field in another app, as one reading found it. It prints only its length, so that it
  /// never ends up in a log.
  struct FieldText: Sendable, Equatable, Wordless {
    /// In UTF-16 units, as Accessibility counts them.
    static let longest = 20_000

    /// With ordinary spaces and straight quotes, because editors put in others. Each is one UTF-16 unit, so a
    /// range converts to the same `NSRange` as in the app.
    let string: String
    /// Empty at a caret. Nil when the app does not say.
    let selection: Range<String.Index>?

    /// Nil for a text over `longest`.
    init?(_ text: String, selection: NSRange?) {
      guard text.utf16.count <= Self.longest else { return nil }
      var string = Self.plain(text)
      string.makeContiguousUTF8()
      self.string = string
      self.selection = selection.flatMap { Range($0, in: string) }
    }

    static func plain(_ text: String) -> String {
      String(
        String.UnicodeScalarView(
          text.unicodeScalars.map { scalar in
            switch scalar {
            case "\u{a0}", "\u{202f}": " "
            case "\u{2018}", "\u{2019}": "'"
            case "\u{201c}", "\u{201d}", "\u{201e}": "\""
            case "\u{2028}", "\u{2029}", "\r": "\n"
            default: scalar
            }
          }))
    }

    /// Where the pasted text stands as whole words, but for the spaces around it. It ends at the caret. The
    /// person may have moved on, so the only place of a longer text counts too. A short one, such as "ok", may
    /// stand in another field by chance, so there the app must not say that the caret is elsewhere.
    func place(of pasted: String) -> Range<String.Index>? {
      let pasted = Self.plain(pasted).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !pasted.isEmpty else { return nil }
      let places = string.ranges(of: pasted).filter(isWhole)
      let atCaret = places.last { place in
        guard let caret = selection?.lowerBound, place.upperBound <= caret else { return false }
        return string[place.upperBound..<caret].allSatisfy(\.isWhitespace)
      }
      let isLong = pasted.split { !$0.isPartOfWord }.count >= VocabularyIndex.longestSpan
      return atCaret ?? (places.count == 1 && (selection == nil || isLong) ? places.first : nil)
    }

    /// Whether no word goes on past an end of `range`.
    private func isWhole(_ range: Range<String.Index>) -> Bool {
      func isCut(at index: String.Index) -> Bool {
        string[..<index].last?.isPartOfWord == true && string[index...].first?.isPartOfWord == true
      }
      return !isCut(at: range.lowerBound) && !isCut(at: range.upperBound)
    }

    /// The word at `range` with everything up to the next spaces. Nil between spaces.
    func word(around range: Range<String.Index>) -> Range<String.Index>? {
      let start = string[..<range.lowerBound].lastIndex(where: \.isWhitespace).map(string.index(after:))
      let end = string[range.upperBound...].firstIndex(where: \.isWhitespace)
      let word = (start ?? string.startIndex)..<(end ?? string.endIndex)
      return word.isEmpty ? nil : word
    }

    /// The last word that starts before `caret`.
    func word(before caret: String.Index) -> Range<String.Index>? {
      string[..<caret].lastIndex { !$0.isWhitespace }.flatMap {
        word(around: $0..<string.index(after: $0))
      }
    }

    /// The caret stands before the text, as in an empty field where the app shows what to write there.
    var isPlaceholder: Bool { selection?.upperBound == string.startIndex }

    /// Whether this is likely the same text, after an app put another field in place of the one it was in.
    func holdsMost(of old: FieldText) -> Bool {
      old.words.intersection(words).count * 2 > old.words.count
    }

    var words: Set<Substring> { Set(string.split { !$0.isPartOfWord }) }

    var description: String { "FieldText(\(string.utf16.count))" }
  }

  /// The one part that differs between two readings of a field.
  struct TextChange {
    private let before: String
    private let after: String
    private let removed: Range<String.Index>
    /// What stands in `after` in place of the old part. Empty after a deletion.
    let inserted: Range<String.Index>

    init(from old: FieldText, to new: FieldText) {
      before = old.string
      after = new.string
      let (old, new) = (before.unicodeScalars, after.unicodeScalars)
      var (start, newStart) = (old.startIndex, new.startIndex)
      while start < old.endIndex, newStart < new.endIndex, old[start] == new[newStart] {
        old.formIndex(after: &start)
        new.formIndex(after: &newStart)
      }
      var (end, newEnd) = (old.endIndex, new.endIndex)
      while end > start, newEnd > newStart {
        let (last, newLast) = (old.index(before: end), new.index(before: newEnd))
        guard old[last] == new[newLast] else { break }
        (end, newEnd) = (last, newLast)
      }
      removed = start..<end
      inserted = newStart..<newEnd
    }

    var isEmpty: Bool { removed.isEmpty && inserted.isEmpty }

    /// Where the word at `place` of the old text stands now. Nil when the change reached into it.
    func moved(_ place: Range<String.Index>) -> Range<String.Index>? {
      guard place.upperBound <= removed.lowerBound || place.lowerBound >= removed.upperBound else {
        return nil
      }
      let word = shifted(place)
      guard after[..<word.lowerBound].last?.isPartOfWord != true,
        after[word.upperBound...].first?.isPartOfWord != true
      else { return nil }
      return word
    }

    /// Where `part` of the old text stands now, and whether the change is inside it. At an edge of the part,
    /// new text is inside when it goes on with the last word, or with the last change inside, which ended at
    /// `end`. So a word that is deleted and written again is inside, and the next word is not.
    func followed(
      _ part: Range<String.Index>, after end: String.Index?
    ) -> (part: Range<String.Index>, isInside: Bool) {
      let place = removed.lowerBound
      let isInside: Bool
      if !removed.isEmpty {
        isInside = removed.overlaps(part)
      } else if place == part.lowerBound || place == part.upperBound {
        let first = after[inserted].first
        isInside =
          place == end && first?.isWhitespace == false
          || place == part.upperBound && first?.isPartOfWord == true
      } else {
        isInside = part.contains(place)
      }
      guard isInside else { return (shifted(part), false) }
      let start = fromStart(min(part.lowerBound, removed.lowerBound))
      return (start..<fromEnd(max(part.upperBound, removed.upperBound)), true)
    }

    /// For a place before or after the change.
    private func shifted(_ place: Range<String.Index>) -> Range<String.Index> {
      place.upperBound <= removed.lowerBound
        ? fromStart(place.lowerBound)..<fromStart(place.upperBound)
        : fromEnd(place.lowerBound)..<fromEnd(place.upperBound)
    }

    private func fromStart(_ index: String.Index) -> String.Index {
      after.utf8.index(
        after.startIndex, offsetBy: before.utf8.distance(from: before.startIndex, to: index))
    }

    private func fromEnd(_ index: String.Index) -> String.Index {
      after.utf8.index(after.endIndex, offsetBy: before.utf8.distance(from: before.endIndex, to: index))
    }
  }

  extension Character {
    fileprivate var isPartOfWord: Bool { isLetter || isNumber }
  }
#endif
