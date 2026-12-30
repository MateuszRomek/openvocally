/// The terms a transcript may contain, before the dictionary has said which of the words heard are
/// ordinary. Look up `questions`, then ask for the `text`.
public struct Correction: Sendable {
  struct Candidate: Sendable {
    let words: Range<Int>
    let range: Range<String.Index>
    /// Nil when the text already has the term.
    let replacement: String?
    /// 0 when the letters are the term's own or a taught spelling's, else the distance in sound.
    let distance: Double
    let objections: [Objection]
  }

  /// A reason to leave the text alone: each of these words is ordinary, in one of its spellings.
  struct Objection: Sendable {
    let words: [Set<WordQuestion>]

    init(_ words: some Sequence<Word>, in language: WordQuestion.Language = .any) {
      self.words = words.map {
        [WordQuestion($0.original, in: language), WordQuestion($0.lower, in: language)]
      }
    }

    init(_ word: String) {
      words = [[WordQuestion(word)]]
    }

    /// One for each of `words`: all of them are Polish, and that one is not English in any spelling.
    static func onlyPolish(_ words: [Word]) -> [Objection] {
      let polish = Objection(words, in: .polish).words
      return words.map { word in
        Objection(
          words: polish + [
            [WordQuestion(word.original, in: .notEnglish)], [WordQuestion(word.lower, in: .notEnglish)],
          ])
      }
    }

    private init(words: [Set<WordQuestion>]) {
      self.words = words
    }

    func holds(_ ordinary: Set<WordQuestion>) -> Bool {
      words.allSatisfy { !$0.isDisjoint(with: ordinary) }
    }
  }

  private let original: String
  /// Best first.
  private let candidates: [Candidate]

  /// Every word whose being ordinary changes the result.
  public let questions: Set<WordQuestion>

  init(of text: String, candidates: [Candidate]) {
    original = text
    // The sort is stable, so of equal candidates the one found first wins.
    self.candidates = candidates.sorted {
      ($0.distance, -$0.words.count, $0.words.lowerBound) < (
        $1.distance, -$1.words.count, $1.words.lowerBound
      )
    }
    questions = candidates.reduce(into: []) { questions, candidate in
      for word in candidate.objections.flatMap(\.words) { questions.formUnion(word) }
    }
  }

  /// The corrected text, given which of the `questions` are ordinary words.
  public func text(ordinary: Set<WordQuestion>) -> String {
    text(of: original.startIndex..<original.endIndex, ordinary: ordinary)
  }

  /// What the corrected text has for `range` of the original. A term that starts or ends outside it is
  /// there as a whole.
  public func text(of range: Range<String.Index>, ordinary: Set<WordQuestion>) -> String {
    var taken: Set<Int> = []
    var chosen: [Candidate] = []
    for candidate in candidates
    where taken.isDisjoint(with: candidate.words)
      && !candidate.objections.contains(where: { $0.holds(ordinary) })
    {
      taken.formUnion(candidate.words)
      chosen.append(candidate)
    }
    var text = ""
    var start = range.lowerBound
    var end = original.startIndex
    for candidate in chosen.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
      // Two terms can claim one symbol: `Kahoot!` and `!important` in "kahoot!important".
      guard let replacement = candidate.replacement, candidate.range.lowerBound >= end else { continue }
      end = candidate.range.upperBound
      guard candidate.range.overlaps(range) else { continue }
      if start < candidate.range.lowerBound { text += original[start..<candidate.range.lowerBound] }
      text += replacement
      start = end
    }
    return start < range.upperBound ? text + original[start..<range.upperBound] : text
  }
}
