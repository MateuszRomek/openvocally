#if FEATURE_LEARN_FROM_EDITS
  import Foundation

  /// The text of a field in another app, as one reading found it. It prints only its length, so that it
  /// never ends up in a log.
  struct FieldText: Sendable, Equatable, Wordless {
    /// In UTF-16 units, as Accessibility counts them.
    static let longest = 100_000

    /// With ordinary spaces in place of non-breaking ones, which web editors put in. Both are one UTF-16
    /// unit, so a range converts to the same `NSRange` as in the app.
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

    private static func plain(_ text: String) -> String { text.replacing("\u{a0}", with: " ") }

    /// Where the pasted text stands word for word. Of several places it is the one that ends at the caret.
    func place(of pasted: String) -> Range<String.Index>? {
      let places = string.ranges(of: Self.plain(pasted))
      return places.count == 1 ? places.first : places.first { $0.upperBound == selection?.lowerBound }
    }

    /// The word at `range` with everything up to the next spaces. Nil between spaces.
    func word(around range: Range<String.Index>) -> Range<String.Index>? {
      let start = string[..<range.lowerBound].lastIndex(where: \.isWhitespace).map(string.index(after:))
      let end = string[range.upperBound...].firstIndex(where: \.isWhitespace)
      let word = (start ?? string.startIndex)..<(end ?? string.endIndex)
      return word.isEmpty ? nil : word
    }

    var words: Set<Substring> { Set(string.split { !$0.isPartOfWord }) }

    var description: String { "FieldText(\(string.utf16.count))" }
  }

  /// Holds words of the person, and prints only its name, so that they never end up in a log.
  protocol Wordless: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

  extension Wordless {
    var description: String { String(describing: Self.self) }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: []) }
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
      let (old, new) = (before.utf8, after.utf8)
      let length = old.distance(from: place.lowerBound, to: place.upperBound)
      let start: String.Index
      if place.upperBound <= removed.lowerBound {
        start = new.index(new.startIndex, offsetBy: old.distance(from: old.startIndex, to: place.lowerBound))
      } else if place.lowerBound >= removed.upperBound {
        start = new.index(new.endIndex, offsetBy: old.distance(from: old.endIndex, to: place.lowerBound))
      } else {
        return nil
      }
      let end = new.index(start, offsetBy: length)
      guard after[..<start].last?.isPartOfWord != true, after[end...].first?.isPartOfWord != true else {
        return nil
      }
      return start..<end
    }
  }

  extension Character {
    fileprivate var isPartOfWord: Bool { isLetter || isNumber }
  }
#endif
