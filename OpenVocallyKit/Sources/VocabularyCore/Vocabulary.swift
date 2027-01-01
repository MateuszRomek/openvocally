/// The words the user wants written their way.
public struct Vocabulary: Sendable, Equatable {
  public struct Entry: Sendable, Equatable {
    /// Exactly as it must be written, such as `GitHub`.
    public var term: String
    /// The wrong spellings of the term, such as `githab`. Each always becomes the term, even when it is
    /// an ordinary word, because the user listed it.
    public var wrongSpellings: [String]
    /// The term was learned as it stood in a text, such as `Zustanda`, and its base form is not known. Then a
    /// close sound is no sign of it, because "Zustandem" and "Zustand" are right too.
    public var mayHaveEnding: Bool

    public init(term: String, wrongSpellings: [String] = [], mayHaveEnding: Bool = false) {
      self.term = term
      self.wrongSpellings = wrongSpellings
      self.mayHaveEnding = mayHaveEnding
    }
  }

  public let entries: [Entry]

  public init(entries: [Entry] = []) {
    self.entries = entries
  }
}

extension Vocabulary: Codable {}

extension Vocabulary.Entry: Codable {
  private enum CodingKeys: String, CodingKey {
    case term
    /// The name in the files that exist.
    case wrongSpellings = "soundsLike"
    /// Only in the entries that have it. An app that does not know it reads the file all the same.
    case mayHaveEnding
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      term: try values.decode(String.self, forKey: .term),
      wrongSpellings: try values.decodeIfPresent([String].self, forKey: .wrongSpellings) ?? [],
      // Any other value counts as no mark, so that it never costs the user the whole file.
      mayHaveEnding: (try? values.decode(Bool.self, forKey: .mayHaveEnding)) ?? false)
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(term, forKey: .term)
    try values.encode(wrongSpellings, forKey: .wrongSpellings)
    if mayHaveEnding { try values.encode(true, forKey: .mayHaveEnding) }
  }
}
