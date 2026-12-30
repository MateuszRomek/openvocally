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
  static let all = masculine.union(feminine).union(afterK)

  /// Polish writes `ki` and `gi`, but `ty` and `ry`.
  static func fits(_ ending: String, after stem: Substring) -> Bool {
    let isHard = stem.last == "k" || stem.last == "g"
    return switch ending {
    case "i": isHard
    case "y": !isHard
    default: true
    }
  }
}
