import Foundation

/// Polish case endings, and the English plural, that a term can take.
enum Ending {
  static let longest = 3
  static let masculine: Set<String> = [
    "", "a", "u", "y", "i", "ę", "ą", "ie", "em", "iem", "owi", "om", "ami", "ach", "ów", "ze", "zie", "s",
  ]
  /// These follow a term that lost its final `a`: Figma, Figmy, Figmie.
  static let feminine: Set<String> = [
    "y", "i", "ie", "ę", "ą", "o", "ze", "om", "ami", "ach", "ej", "iej",
  ]
  /// The final `e` of Claude and Supabase is silent, so a spoken ending takes its place.
  static let afterSilentE = masculine.subtracting(["", "s", "y", "i"])
  /// Żabka, Żabce.
  static let afterK: Set<String> = ["ce"]
  /// Ikea, Ikei.
  static let afterE: Set<String> = ["ei"]
  /// Jagielski, Jagielskiego.
  static let adjective: Set<String> = ["ego", "emu", "m", "ch", "mi"]
  /// Jakuszyce, Jakuszycach.
  static let plural: Set<String> = ["om", "ami", "ach"]
  static let all = masculine.union(feminine).union(afterK).union(afterE).union(adjective)

  static func isAdjective(_ term: String) -> Bool {
    ["ski", "cki", "dzki"].contains(where: term.hasSuffix)
  }

  /// Jakuszyce, Katowice, Pabianice and Kielce, but not device: "na device'ach".
  static func isPlural(_ term: String) -> Bool {
    ["zyce", "życe", "wice", "nice", "lce"].contains(where: term.hasSuffix)
  }

  /// The `y` of Netlify is a vowel, and the one of deploy is not.
  static func endsWithVowelY(_ term: String) -> Bool {
    term.last == "y" && !"aeiou".contains(term.dropLast().last ?? "a")
  }

  /// Polish writes `ki` and `gi`, but `ty` and `ry`.
  static func fits(_ ending: String, after stem: Substring) -> Bool {
    let isHard = stem.last == "k" || stem.last == "g"
    return switch ending {
    case "i": isHard
    case "y": !isHard
    case "ego", "emu", "m", "ch", "mi": stem.hasSuffix("ki")
    default: true
    }
  }
}

#if FEATURE_LEARN_FROM_EDITS
  extension Ending {
    /// The names that the corrector would write as `word` with one of these endings.
    static func bases(of word: String) -> Set<String> {
      var bases: Set<String> = []
      let lower = word.lowercased()
      for length in 1...longest where word.count > length + 2 {
        let stem = String(word.dropLast(length))
        let ending = String(lower.suffix(length))
        guard fits(ending, after: lower.dropLast(length)) else { continue }
        if ending != "s", masculine.contains(ending) { bases.insert(stem) }
        if adjective.contains(ending), isAdjective(stem) { bases.insert(stem) }
        if feminine.contains(ending) { bases.insert(stem + "a") }
        if afterSilentE.contains(ending) { bases.insert(stem + "e") }
        if afterK.contains(ending) { bases.insert(stem + "ka") }
        if afterE.contains(ending) { bases.insert(stem + "ea") }
        if plural.contains(ending), isPlural(stem + "e") { bases.insert(stem + "e") }
      }
      return bases
    }

    /// The base form of a word whose ending belongs to one kind of name only: Supabase'a, Jagielskiego and
    /// Jagielską.
    static func certainBase(of word: String) -> String? {
      if let apostrophe = word.lastIndex(where: { "'\u{2019}".contains($0) }),
        all.contains(word[word.index(after: apostrophe)...].lowercased())
      {
        return String(word[..<apostrophe])
      }
      guard !word.contains(" ") else { return nil }
      for ending in adjective where word.hasSuffix(ending) && isAdjective(String(word.dropLast(ending.count)))
      {
        return String(word.dropLast(ending.count))
      }
      for ending in ["ą", "iej"]
      where word.hasSuffix(ending) && isAdjective(word.dropLast(ending.count) + "i") {
        return word.dropLast(ending.count) + "a"
      }
      return nil
    }

    /// Whether the two are forms of one name: Zustand and Zustanda, Playwright and Playwrighcie, Gołąbek and
    /// Gołąbka, Zalando and Zalandem.
    static func isSameName(_ word: String, as other: String) -> Bool {
      if !forms(of: word).isDisjoint(with: forms(of: other)) { return true }
      let prefix = word.commonPrefix(with: other).count
      let ends = (String(word.dropFirst(prefix)), String(other.dropFirst(prefix)))
      return isForm(ends.1, of: ends.0) || isForm(ends.0, of: ends.1)
    }

    /// Whether a name that ends with `end` can end with `changed` instead.
    private static func isForm(_ changed: String, of end: String) -> Bool {
      ["a", "e", "o", "é"].contains(end) && all.contains(changed)
        || stemChanges.contains { stem, soft in
          (end == stem || end == stem + "a") && changed.hasPrefix(soft)
        }
    }

    static func forms(of word: String) -> Set<String> {
      var forms = bases(of: word).union([word])
      if let base = certainBase(of: word) { forms.insert(base) }
      return forms
    }

    /// The end of a name and what it is before an ending.
    private static let stemChanges = [
      ("t", "ci"), ("st", "ści"), ("d", "dzi"), ("r", "rz"), ("ł", "l"), ("k", "c"), ("g", "dz"),
      ("ek", "k"), ("ec", "c"), ("iec", "c"), ("ń", "ni"),
    ]
  }
#endif
