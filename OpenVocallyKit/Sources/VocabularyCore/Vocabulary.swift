/// The words the user wants written their way.
public struct Vocabulary: Sendable, Equatable {
  public struct Entry: Sendable, Equatable {
    /// Exactly as it must be written, such as `GitHub`.
    public var term: String
    /// How the term sounds, spelled as a model may write it, such as `githab`.
    public var soundsLike: [String]
    /// The forms that replace an ordinary word too, such as `kursor` for Cursor: spellings of
    /// `soundsLike`, or the term itself as a word, such as `cursor`.
    public var always: [String]

    public init(term: String, soundsLike: [String] = [], always: [String] = []) {
      self.term = term
      self.soundsLike = soundsLike
      self.always = always
    }

    public func isAlways(_ form: String) -> Bool {
      always.contains { VocabularyIndex.isSame($0, as: form) }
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
      soundsLike: try values.decodeIfPresent([String].self, forKey: .soundsLike) ?? [],
      always: try values.decodeIfPresent([String].self, forKey: .always) ?? [])
  }
}
