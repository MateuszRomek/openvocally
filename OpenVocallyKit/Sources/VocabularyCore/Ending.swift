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
  /// Netlify, Netlify'u.
  static let afterY = masculine.subtracting(["y", "i", "ie"])
  /// Żabka, Żabce.
  static let afterK: Set<String> = ["ce"]
  /// Ikea, Ikei.
  static let afterE: Set<String> = ["ei"]
  /// Jagielski, Jagielskiego.
  static let adjective: Set<String> = ["", "ego", "emu", "m", "ch", "mi", "s"]
  /// These follow a plural name that lost its final `e`: Jakuszyce, Jakuszycach.
  static let plural: Set<String> = ["om", "ami", "ach"]
  static let all = masculine.union(feminine).union(afterK).union(afterE).union(adjective)

  /// The `y` of Netlify is a vowel, and the one of deploy is not: "po deployu".
  static func hasFinalVowelY(_ term: String) -> Bool {
    term.last == "y" && !(term.dropLast().last.map { "aeiou".contains($0) } ?? true)
  }

  /// Jagielski, Słowacki, Zawadzki.
  static func isAdjective(_ term: String) -> Bool {
    ["ski", "cki", "dzki"].contains(where: term.hasSuffix)
  }

  /// Jakuszyce, Katowice, Pabianice and Kielce, but not device: "na device'ach".
  static func isPlural(_ term: String) -> Bool {
    ["yce", "wice", "nice", "lce"].contains(where: term.hasSuffix)
  }

  /// Polish writes `ki` and `gi`, but `ty` and `ry`. An `s` after another one is not a plural: "post gress"
  /// is Postgres.
  static func fits(_ ending: String, after stem: Substring) -> Bool {
    let isHard = stem.last == "k" || stem.last == "g"
    return switch ending {
    case "i": isHard
    case "y": !isHard
    case "s": stem.last != "s" && stem.last != "x"
    case "ego", "emu", "m", "ch", "mi": stem.hasSuffix("ki")
    default: true
    }
  }
}
