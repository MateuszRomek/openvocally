/// The words the user wants written their way.
public struct Vocabulary: Sendable, Equatable {
  public struct Entry: Sendable, Equatable {
    /// Exactly as it must be written, such as `GitHub`.
    public var term: String
    /// The wrong spellings of the term, such as `githab`. Each always becomes the term, even when it is
    /// an ordinary word, because the user listed it.
    public var soundsLike: [String]

    public init(term: String, soundsLike: [String] = []) {
      self.term = term
      self.soundsLike = soundsLike
    }
  }

  public let entries: [Entry]

  public init(entries: [Entry] = []) {
    self.entries = entries
  }
}

extension Vocabulary: Codable {}

extension Vocabulary.Entry: Codable {
  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      term: try values.decode(String.self, forKey: .term),
      soundsLike: try values.decodeIfPresent([String].self, forKey: .soundsLike) ?? [])
  }
}
