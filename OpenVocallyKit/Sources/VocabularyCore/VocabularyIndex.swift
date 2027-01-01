/// A vocabulary prepared for matching. Building it costs more than a correction, so build it once
/// per vocabulary change.
public struct VocabularyIndex: Sendable {
  struct Term: Sendable {
    let text: String
    let wordCount: Int
    /// Only lowercase letters and spaces, such as `webhook`: a sentence start may capitalize it.
    let isPlain: Bool
    /// Starts lowercase with a capital inside, such as `useState`: its first word is often a verb.
    let isCamelCase: Bool
    /// The symbols around `.env`, `C++` and `Kahoot!`, which the text may have already.
    let leadingSymbols: Substring
    let trailingSymbols: Substring
    /// Ends as an English possessive does, such as `McDonald's`.
    let isContraction: Bool
    /// Written only for its own letters and its wrong spellings, never for a close sound.
    let mayHaveEnding: Bool

    init(_ entry: Vocabulary.Entry) {
      let text = entry.term
      self.text = text
      wordCount = entry.term.split { !$0.isLetter && !$0.isNumber }.count
      isPlain = entry.term.allSatisfy { $0 == " " || $0.isLetter && !$0.isUppercase }
      isCamelCase = !isPlain && entry.term.first?.isLowercase == true
      leadingSymbols = text.prefix { !$0.isLetter && !$0.isNumber }
      let end = text.lastIndex { $0.isLetter || $0.isNumber }
      trailingSymbols = end.map { text[text.index(after: $0)...] } ?? ""
      isContraction = Word.contraction(in: text[...]) != nil
      mayHaveEnding = entry.mayHaveEnding
    }
  }

  /// One way to say a term.
  struct Form: Sendable {
    let term: Int
    /// How many letters the term loses before an ending is added.
    let cut: Int
    let endings: Set<String>
    /// Letter counts after which the form may be split: at its own spaces and inner capitals.
    let breaks: Set<Int>
    /// Letter counts after which a new word starts in a wrong spelling. Nil for the term's own letters.
    /// Words heard with exactly these gaps change even when they are ordinary words.
    let wrongSpellingGaps: Set<Int>?
    /// Matches only the same letters, and never ordinary words, not even as a wrong spelling: "Pula skim"
    /// is not Pulaski, and "nic" is not Nice.
    let sparesOrdinary: Bool
    /// Ends as an English possessive does, or its term does.
    let isContraction: Bool
  }

  struct Sounding: Sendable {
    let form: Int
    let key: SoundKey
  }

  /// The most words one term can be heard as.
  package static let longestSpan = 4
  /// A shorter wrong spelling is an ordinary syllable too often.
  private static let shortestWrongSpelling = 3
  /// A shorter wrong spelling counts only as a whole word, because with an ending it is often another word.
  private static let shortestInflectedWrongSpelling = 4

  private(set) var terms: [Term] = []
  private(set) var forms: [Form] = []
  private(set) var formsByLetters: [String: [Int]] = [:]
  /// The forms that a span may sound close to, by the span's word count and by the form's number of
  /// sounds. A span has at most one word more than the form.
  private(set) var soundings: [[[Sounding]]] = Array(
    repeating: Array(repeating: [], count: SoundKey.longest), count: longestSpan + 1)
  private(set) var longestSpan = 2
  private(set) var hasContractions = false

  public init(_ vocabulary: Vocabulary) {
    for entry in vocabulary.entries {
      guard Self.canUse(term: entry.term) else { continue }
      terms.append(Term(entry))
      add(entry.term, isWrong: false)
      for spelling in entry.wrongSpellings where Self.problem(with: spelling) == nil {
        add(spelling, isWrong: true)
      }
    }
  }

  public var isEmpty: Bool { terms.isEmpty }

  /// Whether a term has a letter or a digit to find it by.
  public static func canUse(term: String) -> Bool { !letters(of: term).isEmpty }

  /// Why a wrong spelling could have no effect.
  public enum SpellingProblem: Sendable {
    /// Under three letters.
    case tooShort
    /// Over four words.
    case tooLong
    /// Reads as a path, an address or code, such as `foo/bar`, and a correction leaves those alone.
    case hasSymbols
  }

  public static func problem(with spelling: String) -> SpellingProblem? {
    if letters(of: spelling).count < shortestWrongSpelling { return .tooShort }
    let words = Word.words(in: spelling[...])
    if words.count > longestSpan { return .tooLong }
    return canBeHeard(words) ? nil : .hasSymbols
  }

  /// Whether a correction can read the words as one term.
  static func canBeHeard(_ words: [Word]) -> Bool {
    words.first?.isGluedBefore == false && words.last?.isGluedAfter == false
      && !words.dropLast().contains { $0.gap == .barrier }
  }

  /// Whether two spellings are the same to a correction, whatever their case, spaces and symbols.
  public static func isSame(_ spelling: String, as other: String) -> Bool {
    letters(of: spelling) == letters(of: other)
  }

  private static func letters(of text: String) -> String {
    text.lowercased().filter { $0.isLetter || $0.isNumber }
  }

  /// Adds a way to say the last term.
  private mutating func add(_ spelling: String, isWrong: Bool) {
    let term = terms[terms.count - 1]
    let letters = Self.letters(of: spelling)
    let breaks = Self.breaks(in: spelling)
    let wrongSpellingGaps = isWrong ? Self.gaps(in: spelling) : nil
    let isContraction = term.isContraction || Word.contraction(in: spelling[...]) != nil
    hasContractions = hasContractions || isContraction
    let wordCount = max(term.wordCount, breaks.count)
    longestSpan = max(longestSpan, min(Self.longestSpan, breaks.count + 2))

    func put(_ stem: Substring, cut: Int, endings: Set<String>, sparesOrdinary: Bool = false) {
      guard !stem.isEmpty else { return }
      let form = forms.count
      let stem = String(stem)
      forms.append(
        Form(
          term: terms.count - 1, cut: cut, endings: endings, breaks: breaks,
          wrongSpellingGaps: wrongSpellingGaps, sparesOrdinary: sparesOrdinary,
          isContraction: isContraction))
      formsByLetters[stem, default: []].append(form)
      guard !sparesOrdinary, !term.mayHaveEnding else { return }
      let key = SoundKey(stem)
      if key.isComplete, Closeness.isLongEnough(key), key.count < SoundKey.longest {
        for count in 1...min(wordCount + 1, Self.longestSpan) {
          soundings[count][key.count].append(Sounding(form: form, key: key))
        }
      }
    }

    if !term.trailingSymbols.isEmpty || term.mayHaveEnding && !isWrong
      || isWrong && letters.count < Self.shortestInflectedWrongSpelling
    {
      put(letters[...], cut: 0, endings: [""])
    } else if term.text.count > 3, term.text.hasSuffix("a"), letters.hasSuffix("a") {
      put(letters[...], cut: 0, endings: [""])
      put(letters.dropLast(), cut: 1, endings: Ending.feminine)
      if term.text.hasSuffix("ka"), letters.hasSuffix("ka") {
        put(letters.dropLast(2), cut: 2, endings: Ending.afterK)
      } else if term.text.hasSuffix("ea"), letters.hasSuffix("ea") {
        put(letters.dropLast(2), cut: 2, endings: Ending.afterE, sparesOrdinary: true)
      }
    } else {
      put(letters[...], cut: 0, endings: Ending.masculine)
      if Ending.isAdjective(term.text), letters.hasSuffix("ki") {
        put(letters[...], cut: 0, endings: Ending.adjective, sparesOrdinary: true)
      } else if Ending.isPlural(term.text), letters.hasSuffix("ce") {
        // Before the silent `e`, which would give "Jakuszyce'ach".
        put(letters.dropLast(), cut: 1, endings: Ending.plural)
        put(letters.dropLast(), cut: 1, endings: [""], sparesOrdinary: true)
      }
      if term.text.hasSuffix("e"), letters.hasSuffix("e") {
        put(letters.dropLast(), cut: 0, endings: Ending.afterSilentE)
      }
    }
  }

  private static func gaps(in spelling: String) -> Set<Int> {
    var count = 0
    return Set(
      Word.words(in: spelling[...]).dropLast().map { word in
        count += word.lower.count
        return count
      })
  }

  private static func breaks(in spelling: String) -> Set<Int> {
    var breaks: Set<Int> = []
    var count = 0
    var followsLowercase = false
    for character in spelling {
      guard character.isLetter || character.isNumber else {
        breaks.insert(count)
        followsLowercase = false
        continue
      }
      if character.isUppercase, followsLowercase { breaks.insert(count) }
      followsLowercase = character.isLowercase
      count += 1
    }
    return breaks
  }
}

/// How close two sounds must be to count as the same term.
enum Closeness {
  private static let shortest = 5
  private static let share = 0.22
  /// Under this many sounds only one close sound may differ.
  private static let strictBelow = 7

  static func isLongEnough(_ key: SoundKey) -> Bool { key.count >= shortest }

  /// Lengths of keys that could be close to one of `count` sounds.
  static func counts(near count: Int) -> ClosedRange<Int>? {
    let reach = Int(share * Double(count)) + 1
    let first = max(shortest, count - reach)
    let last = min(SoundKey.longest - 1, count + reach)
    return first <= last ? first...last : nil
  }

  /// The distance as a share of the length, or nil when the keys are not close.
  static func distance(_ heard: SoundKey, _ form: SoundKey, row: inout [Int]) -> Double? {
    let length = max(heard.count, form.count)
    let limit = length < strictBelow ? 1 : Int(share * 2 * Double(length) + 1e-9)
    guard let halves = heard.distance(to: form, limit: limit, row: &row) else { return nil }
    return Double(halves) / 2 / Double(length)
  }
}
