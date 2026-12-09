#if FEATURE_CAPTURE
  import Foundation
  import Testing

  @testable import DictationCore
  @testable import Storage

  struct CaptureStoreTests {
    private let folder: URL
    private let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])

    init() throws {
      folder = try temporaryDirectory().appending(path: "Captures", directoryHint: .isDirectory)
    }

    private func files() throws -> Set<String> {
      Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
    }

    private func save(_ captures: [ScreenCapture], to database: AppDatabase) async throws {
      try await database.save(
        DictationEntry(
          session: SessionID(raw: 1), mode: .toggle, pressedAt: HostTime(ticks: 0),
          recordingDuration: .seconds(1),
          transcript: try #require(Transcript("hello")), target: nil, captures: captures))
    }

    private func onlyTranscriptID(_ database: AppDatabase) async throws -> TranscriptItem.ID {
      try #require(try await database.transcriptPage(limit: 1).items.first?.id)
    }

    @Test func aScreenshotExistsUnderItsFinalNameWhenItIsReturned() async throws {
      let store = CaptureStore(folder: folder, database: try AppDatabase.inMemory())
      let capture = try await store.saveScreenshot(png)
      #expect(CaptureStore.isCaptureName(capture.fileName))
      #expect(try files() == [capture.fileName])
      #expect(try Data(contentsOf: folder.appending(path: capture.fileName)) == png)
    }

    @Test func aFailedRenameReturnsNoCaptureAndLeavesNoPartialFile() async throws {
      let name = "20231114-221320-000-000000000001.png"
      let store = CaptureStore(
        folder: folder, database: try AppDatabase.inMemory(), mintName: { _, _ in name })
      try FileManager.default.createDirectory(
        at: folder.appending(path: name), withIntermediateDirectories: true)
      await #expect(throws: (any Error).self) { try await store.saveScreenshot(png) }
      #expect(try files() == [name])
    }

    @Test func aVideoBecomesACaptureOnlyWhenSealed() async throws {
      let store = CaptureStore(folder: folder, database: try AppDatabase.inMemory())
      let reservation = try await store.reserveVideo()
      let partial = reservation.url
      let name = reservation.fileName
      try Data([1, 2, 3]).write(to: partial)
      #expect(try files() == [partial.lastPathComponent])
      #expect(partial.lastPathComponent.hasPrefix("."))
      let capture = try await store.seal(reservation, duration: .seconds(3))
      #expect(capture.fileName == name)
      #expect(capture.kind == .video(duration: .seconds(3)))
      #expect(try files() == [name])
    }

    @Test func aRecordedVideoIsSealedAndAFailedOneLeavesNoFile() async throws {
      struct Denied: Error {}
      let store = CaptureStore(folder: folder, database: try AppDatabase.inMemory())
      let capture = try await store.recordVideo { url in
        try Data([1]).write(to: url)
        return .seconds(4)
      }
      #expect(capture.kind == .video(duration: .seconds(4)))
      #expect(try files() == [capture.fileName])
      await #expect(throws: Denied.self) {
        try await store.recordVideo { url in
          try Data([1]).write(to: url)
          throw Denied()
        }
      }
      #expect(try files() == [capture.fileName])
    }

    @Test(arguments: ["manual", "retention", "all"])
    func everyDeletePathRemovesTheFiles(path: String) async throws {
      let database = try AppDatabase.inMemory()
      let store = CaptureStore(folder: folder, database: database)
      let captures = [try await store.saveScreenshot(png), try await store.saveScreenshot(png)]
      try await save(captures, to: database)
      switch path {
      case "manual": try await database.deleteTranscript(id: try await onlyTranscriptID(database))
      case "retention": try await database.deleteTranscripts(olderThan: .now.addingTimeInterval(60))
      default: try await database.deleteAllTranscripts()
      }
      #expect(try files().count == 2)
      await store.reap()
      #expect(try files().isEmpty)
      #expect(try await trash(database).isEmpty)
    }

    @Test func watchingTheTrashReapsAfterADelete() async throws {
      let database = try AppDatabase.inMemory()
      let store = CaptureStore(folder: folder, database: database)
      try await save([try await store.saveScreenshot(png)], to: database)
      let watch = Task { await store.watchTrash() }
      defer { watch.cancel() }
      try await database.deleteAllTranscripts()
      for _ in 0..<200 where try !files().isEmpty { try await Task.sleep(for: .milliseconds(10)) }
      #expect(try files().isEmpty)
    }

    @Test func reapingSurvivesACrashBetweenTheFileAndTheTrashRow() async throws {
      let database = try AppDatabase.inMemory()
      let store = CaptureStore(folder: folder, database: database)
      let capture = try await store.saveScreenshot(png)
      try await save([capture], to: database)
      try await database.deleteAllTranscripts()
      // The crash: the file is gone but its trash row was never deleted.
      try FileManager.default.removeItem(at: folder.appending(path: capture.fileName))
      await store.reap()
      #expect(try await trash(database).isEmpty)
      await store.reap()
      #expect(try await trash(database).isEmpty)
    }

    @Test func aMalformedTrashNameNeverReachesOutsideTheFolder() async throws {
      let database = try AppDatabase.inMemory()
      let store = CaptureStore(folder: folder, database: database)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let outside = folder.deletingLastPathComponent().appending(path: "keep.png")
      try png.write(to: outside)
      try await database.writer.write { db in
        try db.execute(sql: "INSERT INTO capture_trash (file_name) VALUES ('../keep.png')")
      }
      await store.reap()
      #expect(FileManager.default.fileExists(atPath: outside.path))
      #expect(try await trash(database).isEmpty)
    }

    @Test func twoScreenshotsThroughTheSinkAreSavedWithTheirTranscript() async throws {
      let database = try AppDatabase.inMemory()
      let sink = CaptureStore(folder: folder, database: database).sink
      let captures = [try await sink.saveScreenshot(png), try await sink.saveScreenshot(png)]
      try await save(captures, to: database)
      #expect(try await database.captures(transcriptID: try await onlyTranscriptID(database)) == captures)
      #expect(try files() == Set(captures.map(\.fileName)))
    }

    @Test func aFileThatCannotBeDeletedKeepsItsTrashRow() async throws {
      let database = try AppDatabase.inMemory()
      let store = CaptureStore(folder: folder, database: database)
      let capture = try await store.saveScreenshot(png)
      try await save([capture], to: database)
      try await database.deleteAllTranscripts()
      try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
      defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
      await store.reap()
      #expect(try await trash(database) == [capture.fileName])
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
      await store.reap()
      #expect(try await trash(database).isEmpty)
      #expect(try files().isEmpty)
    }

    @Test func discardDeletesTheFiles() async throws {
      let store = CaptureStore(folder: folder, database: try AppDatabase.inMemory())
      let captures = [try await store.saveScreenshot(png), try await store.saveScreenshot(png)]
      await store.sink.discard(captures)
      #expect(try files().isEmpty)
    }

    private func reopened() async throws -> AppDatabase {
      let url = folder.deletingLastPathComponent().appending(path: "db.sqlite")
      try AppDatabase.open(at: url).close()
      return try AppDatabase.open(at: url)
    }

    private func write(_ name: String, age: TimeInterval) throws {
      let url = folder.appending(path: name)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try png.write(to: url)
      try FileManager.default.setAttributes(
        [.modificationDate: Date.now.addingTimeInterval(-age)], ofItemAtPath: url.path)
    }

    @Test func launchSweepsPartialsAndOldOrphansOnly() async throws {
      let database = try await reopened()
      #expect(!database.wasCreated)
      let saved = "20231114-221320-000-000000000001.png"
      let oldOrphan = "20231114-221321-000-000000000002.png"
      let newOrphan = "20231114-221322-000-000000000003.png"
      let stranger = "notes.txt"
      try write(saved, age: 3 * 86_400)
      try write(oldOrphan, age: 3 * 86_400)
      try write(newOrphan, age: 3_600)
      try write(stranger, age: 3 * 86_400)
      try write(".\(newOrphan).partial", age: 60)
      try await save([screenshot(saved)], to: database)
      await CaptureStore(folder: folder, database: database).prepare()
      #expect(try files() == [saved, newOrphan, stranger])
    }

    @Test func aNewDatabaseLeavesTheFolderAlone() async throws {
      let database = try AppDatabase.inMemory()
      #expect(database.wasCreated)
      let orphan = "20231114-221321-000-000000000002.png"
      try write(orphan, age: 3 * 86_400)
      await CaptureStore(folder: folder, database: database).prepare()
      #expect(try files() == [orphan])
    }

    @Test func namesSortByTimeAndStayInsideTheFolder() {
      let early = CaptureStore.mintName(Date(timeIntervalSince1970: 1_700_000_000.123), "png")
      let late = CaptureStore.mintName(Date(timeIntervalSince1970: 1_700_000_001), "mp4")
      #expect(early.hasPrefix("20231114-221320-123-"))
      #expect(early < late)
      #expect(CaptureStore.isCaptureName(early) && CaptureStore.isCaptureName(late))
      #expect(!CaptureStore.isCaptureName("../\(early)"))
      #expect(!CaptureStore.isCaptureName(".\(early).partial"))
    }
  }
#endif
