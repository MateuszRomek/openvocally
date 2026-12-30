/// The words the user wants written their way.
public struct Vocabulary: Sendable, Equatable {
  public struct Entry: Sendable, Equatable {
    /// Exactly as it must be written, such as `GitHub`.
    public var term: String
    /// How the term sounds, spelled as a model may write it, such as `githab`.
    public var soundsLike: [String]
    /// Replaces an ordinary word that sounds like the term too, such as `kursor` for Cursor.
    public var always: Bool

    public init(term: String, soundsLike: [String] = [], always: Bool = false) {
      self.term = term
      self.soundsLike = soundsLike
      self.always = always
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
      always: try values.decodeIfPresent(Bool.self, forKey: .always) ?? false)
  }
}
