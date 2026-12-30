/// A text with the user's terms written their way, and what stood in their places.
public struct CorrectedText: Sendable, Equatable {
  public enum Part: Sendable, Equatable {
    case kept(String)
    /// `text` replaced `heard`, because `heard` sounds like `term`.
    case changed(text: String, heard: String, term: String)

    public var text: String {
      switch self {
      case .kept(let text), .changed(let text, _, _): text
      }
    }

    public var heard: String {
      switch self {
      case .kept(let text): text
      case .changed(_, let heard, _): heard
      }
    }
  }

  public let parts: [Part]

  init(parts: [Part]) {
    self.parts = parts
  }

  /// A text in which nothing changed.
  public init(unchanged text: String) {
    parts = [.kept(text)]
  }

  public var text: String { parts.map(\.text).joined() }
  public var heard: String { parts.map(\.heard).joined() }
}
