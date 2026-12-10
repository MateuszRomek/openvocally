import Foundation
import GRDB
import Testing

@testable import DictationCore
@testable import Storage

func screenshot(_ name: String, at createdAt: Int64 = 1_700_000_000_000) -> ScreenCapture {
  ScreenCapture(fileName: name, kind: .screenshot, createdAt: createdAt)
}

func trash(_ database: AppDatabase) async throws -> Set<String> {
  Set(try await database.captureTrash(limit: 1000))
}

struct CaptureDatabaseTests {
  private let first = "20231114-221320-000-000000000001.png"
  private let second = "20231114-221321-000-000000000002.mp4"
  private let third = "20231114-221322-000-000000000003.png"

  private func entryWithCaptures(session: UInt64 = 1) throws -> DictationEntry {
    let base = try entry("hello", session: session)
    return DictationEntry(
      session: base.session, mode: base.mode, pressedAt: base.pressedAt,
      recordingDuration: base.recordingDuration, transcript: base.transcript, target: base.target,
      captures: [
        screenshot(first),
        ScreenCapture(
          fileName: second, kind: .video(duration: .milliseconds(4_250)), createdAt: 1_700_000_001_000,
          source: "Safari"),
        screenshot(third),
      ])
  }

  @Test func savesSeveralCapturesForOneTranscriptInOrder() async throws {
    let database = try AppDatabase.inMemory()
    try await database.save(try entryWithCaptures())
    let id = try #require(try await database.transcriptPage(limit: 1).items.first?.id)
    let captures = try await database.captures(transcriptID: id)
    #expect(captures.map(\.fileName) == [first, second, third])
    #expect(captures[1].kind == .video(duration: .milliseconds(4_250)))
    #expect(captures[0].kind == .screenshot)
    #expect(captures.map(\.source) == [nil, "Safari", nil])
  }

  @Test func aTranscriptWithoutCapturesReadsNone() async throws {
    let database = try AppDatabase.inMemory()
    try await database.save(try entry("hello", session: 1))
    try await database.save(try entryWithCaptures(session: 2))
    let items = try await database.transcriptPage(limit: 2).items
    #expect(try await database.captures(transcriptID: try #require(items.first).id).count == 3)
    #expect(try await database.captures(transcriptID: try #require(items.last).id).isEmpty)
  }

  @Test func aCaptureThatFailsToInsertRollsBackTheWholeSave() async throws {
    let database = try AppDatabase.inMemory()
    try await database.save(try entryWithCaptures())
    await #expect(throws: (any Error).self) { try await database.save(try entryWithCaptures(session: 2)) }
    #expect(try await database.transcriptCount() == 1)
  }

  @Test func manualDeleteQueuesTheFilesInTheTrash() async throws {
    let database = try AppDatabase.inMemory()
    try await database.save(try entryWithCaptures())
    let id = try #require(try await database.transcriptPage(limit: 1).items.first?.id)
    #expect(try await database.deleteTranscript(id: id))
    #expect(try await trash(database) == [first, second, third])
  }

  @Test func retentionQueuesOnlyExpiredFiles() async throws {
    let database = try AppDatabase.inMemory()
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    try await database.save(try entryWithCaptures(), savedAt: now.addingTimeInterval(-40 * 86_400))
    try await database.save(
      DictationEntry(
        session: SessionID(raw: 2), mode: .toggle, pressedAt: HostTime(ticks: 0),
        recordingDuration: .seconds(1),
        transcript: try #require(Transcript("kept")), target: nil,
        captures: [screenshot("20231114-221323-000-000000000004.png")]),
      savedAt: now)
    #expect(try await database.deleteTranscripts(olderThan: now.addingTimeInterval(-30 * 86_400)) == 1)
    #expect(try await trash(database) == [first, second, third])
  }

  @Test func deleteAllQueuesEveryFile() async throws {
    let database = try AppDatabase.inMemory()
    try await database.save(try entryWithCaptures())
    try await database.deleteAllTranscripts()
    #expect(try await trash(database) == [first, second, third])
  }

  @Test func aNewDatabaseIsMarkedCreatedAndAReopenedOneIsNot() async throws {
    let url = try temporaryDirectory().appending(path: "db.sqlite")
    let created = try AppDatabase.open(at: url)
    #expect(created.wasCreated)
    try created.close()
    #expect(try !AppDatabase.open(at: url).wasCreated)
  }
}
