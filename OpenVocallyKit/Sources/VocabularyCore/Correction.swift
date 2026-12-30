/// The terms a transcript may contain, before the dictionary has said which of the words heard are
/// ordinary. Look up `questions`, then ask for the corrected text.
public struct Correction: Sendable {
  struct Candidate: Sendable {
    let words: Range<Int>
    let range: Range<String.Index>
    let term: String
    /// Nil when the text already has the term.
    let replacement: String?
    /// 0 when the letters are the term's own or a spoken form's, else the distance in sound.
    let distance: Double
    let objections: [Objection]
  }

  /// A reason to leave the text alone: each of these words is ordinary, in one of its spellings.
  struct Objection: Sendable {
    let words: [Set<String>]

    init(_ words: some Sequence<Word>) {
      self.words = words.map { [$0.original, $0.lower] }
    }

    init(_ word: String) {
      words = [[word]]
    }

    func holds(_ ordinary: Set<String>) -> Bool {
      words.allSatisfy { !$0.isDisjoint(with: ordinary) }
    }
  }

  private let original: String
  /// Best first.
  private let candidates: [Candidate]

  /// Every word whose being ordinary changes the result.
  public let questions: Set<String>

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
  public func corrected(ordinary: Set<String>) -> CorrectedText {
    var taken: Set<Int> = []
    var chosen: [Candidate] = []
    for candidate in candidates
    where taken.isDisjoint(with: candidate.words)
      && !candidate.objections.contains(where: { $0.holds(ordinary) })
    {
      taken.formUnion(candidate.words)
      chosen.append(candidate)
    }
    var parts: [CorrectedText.Part] = []
    var end = original.startIndex
    func keep(upTo next: String.Index) {
      if end < next { parts.append(.kept(String(original[end..<next]))) }
    }
    for candidate in chosen.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
      // Two terms can claim one symbol: `Kahoot!` and `!important` in "kahoot!important".
      guard let replacement = candidate.replacement, candidate.range.lowerBound >= end else { continue }
      keep(upTo: candidate.range.lowerBound)
      let heard = String(original[candidate.range])
      parts.append(.changed(text: replacement, heard: heard, term: candidate.term))
      end = candidate.range.upperBound
    }
    keep(upTo: original.endIndex)
    return CorrectedText(parts: parts)
  }
}
