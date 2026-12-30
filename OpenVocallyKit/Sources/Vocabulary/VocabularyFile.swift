import Foundation
import VocabularyCore

/// The vocabulary on disk, as versioned JSON in the app's data folder.
public struct VocabularyFile: Sendable {
  private static let version = 1

  private struct Contents: Codable {
    let version: Int
    let vocabulary: Vocabulary
  }

  private struct Header: Decodable {
    let version: Int
  }

  enum ReadError: Error, Equatable {
    /// Written by a later app version.
    case unknownVersion(Int)
  }

  private let url: URL

  public init(folder: URL) {
    url = folder.appending(path: "vocabulary.json", directoryHint: .notDirectory)
  }

  /// Empty when there is no file.
  public func load() throws -> Vocabulary {
    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch CocoaError.fileReadNoSuchFile {
      return Vocabulary()
    }
    let version = try JSONDecoder().decode(Header.self, from: data).version
    guard version == Self.version else { throw ReadError.unknownVersion(version) }
    return try JSONDecoder().decode(Contents.self, from: data).vocabulary
  }

  public func save(_ vocabulary: Vocabulary) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(Contents(version: Self.version, vocabulary: vocabulary))
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
  }
}
