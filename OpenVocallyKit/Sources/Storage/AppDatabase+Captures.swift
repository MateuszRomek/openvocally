import DictationCore
import GRDB

#if FEATURE_CAPTURE
  extension AppDatabase {
    /// File names whose capture rows were deleted and whose files may still exist.
    func captureTrash(limit: Int) async throws -> [String] {
      try await writer.read { db in
        try String.fetchAll(db, sql: "SELECT file_name FROM capture_trash LIMIT ?", arguments: [limit])
      }
    }

    func emptyCaptureTrash(_ fileNames: [String]) async throws {
      try await writer.write { db in
        for name in fileNames {
          try db.execute(sql: "DELETE FROM capture_trash WHERE file_name = ?", arguments: [name])
        }
      }
    }

    /// The names among `fileNames` that a capture row still holds.
    func savedCaptures(among fileNames: [String]) async throws -> Set<String> {
      try await writer.read { db in
        var saved: Set<String> = []
        for name in fileNames
        where try Bool.fetchOne(
          db, sql: "SELECT EXISTS (SELECT 1 FROM captures WHERE file_name = ?)", arguments: [name]) == true
        {
          saved.insert(name)
        }
        return saved
      }
    }

    /// Emits whether the trash holds anything, again after every change, so deletes made through
    /// any path reach the capture store.
    func captureTrashIsEmpty() -> some AsyncSequence<Bool, any Error> {
      ValueObservation.tracking {
        try Bool.fetchOne($0, sql: "SELECT NOT EXISTS (SELECT 1 FROM capture_trash)") ?? true
      }
      .values(in: writer)
    }

    /// The saved captures of one transcript, in the order they were taken.
    public func captures(transcriptID: TranscriptItem.ID) async throws -> [ScreenCapture] {
      try await writer.read { db in
        try Row.fetchAll(
          db,
          sql: """
            SELECT file_name, kind, created_at, duration_ms, source FROM captures
            WHERE transcript_id = ? ORDER BY ordinal
            """,
          arguments: [transcriptID]
        ).map { row in
          let durationMs: Int64? = row[3]
          let kind: ScreenCapture.Kind =
            if let durationMs { .video(duration: .milliseconds(durationMs)) } else { .screenshot }
          return ScreenCapture(fileName: row[0], kind: kind, createdAt: row[2], source: row[4])
        }
      }
    }
  }
#endif
