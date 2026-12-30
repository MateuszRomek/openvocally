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

  public enum ReadError: Error, Equatable {
    case damaged
    /// Written by a later app version.
    case unknownVersion(Int)
  }

  public let url: URL

  public init(folder: URL) {
    url = folder.appending(path: "vocabulary.json", directoryHint: .notDirectory)
  }

  /// Empty when there is no file.
  func load() throws(ReadError) -> Vocabulary {
    let version: Int
    let data: Data
    do {
      data = try Data(contentsOf: url)
      version = try JSONDecoder().decode(Header.self, from: data).version
    } catch CocoaError.fileReadNoSuchFile {
      return Vocabulary()
    } catch {
      throw .damaged
    }
    guard version == Self.version else { throw .unknownVersion(version) }
    do {
      return try JSONDecoder().decode(Contents.self, from: data).vocabulary
    } catch {
      throw .damaged
    }
  }

  /// Renames the file, if there is one, so a new one can take its place and this one is kept.
  func setAside(at date: Date = .now) throws {
    let time = date.formatted(.iso8601.timeSeparator(.omitted).dateTimeSeparator(.standard))
    let name = "vocabulary-\(time)-\(UUID().uuidString.prefix(4)).json"
    do {
      try FileManager.default.moveItem(
        at: url, to: url.deletingLastPathComponent().appending(path: name, directoryHint: .notDirectory))
    } catch CocoaError.fileNoSuchFile {}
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
