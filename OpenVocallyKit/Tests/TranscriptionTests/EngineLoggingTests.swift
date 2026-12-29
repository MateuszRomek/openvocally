import FluidAudio
import Foundation
import Testing

@testable import Transcription

struct EngineLoggingTests {
  private static let loads: [@Sendable (URL) async throws -> Void] = [
    { _ = try await ParakeetTranscriber.load(.v3, modelDirectory: $0) },
    { _ = try await CohereTranscriber.load(.nano, modelDirectory: $0) },
  ]

  /// One test for both engines, since the level is one value for the whole process. The other
  /// tests that load an engine only ever set it to `.warning`.
  @Test func `loading an engine silences the FluidAudio logs that can carry transcript text`() async {
    for load in Self.loads {
      AppLogger.minimumLevel = .debug
      await #expect(throws: TranscriptionError.modelNotInstalled) {
        try await load(.temporaryDirectory.appending(path: UUID().uuidString))
      }
      #expect(AppLogger.minimumLevel == .warning)
    }
  }
}
