#if FEATURE_CAPTURE
  import DictationCore
  import Foundation
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "storage")

  /// The only writer of the captures folder. Files are named once, when taken, and never renamed,
  /// so a path that was already pasted keeps working. Deleting a capture row queues its file in
  /// the database's trash; the store deletes the file, then the trash entry.
  public actor CaptureStore {
    static let orphanAge: TimeInterval = 24 * 60 * 60
    static let partialSuffix = ".partial"

    public nonisolated let folder: URL
    private let database: AppDatabase
    private let now: @Sendable () -> Date
    private let mintName: @Sendable (Date, String) -> String
    private let fileManager = FileManager()

    /// Keeps the captures in `root/Captures`, next to the database.
    public init(root: URL, database: AppDatabase) {
      self.init(folder: Self.folder(in: root), database: database)
    }

    /// The captures folder under `root`.
    public static func folder(in root: URL) -> URL {
      root.appending(path: "Captures", directoryHint: .isDirectory)
    }

    init(
      folder: URL, database: AppDatabase, now: @escaping @Sendable () -> Date = Date.init,
      mintName: @escaping @Sendable (Date, String) -> String = CaptureStore.mintName
    ) {
      self.folder = folder
      self.database = database
      self.now = now
      self.mintName = mintName
    }

    public nonisolated var sink: ScreenCaptureSink {
      ScreenCaptureSink(
        saveScreenshot: { try await self.saveScreenshot($0) },
        recordVideo: { try await self.recordVideo($0) },
        discard: { await self.discard($0) })
    }

    /// Runs `record` outside the actor, so screenshots and discards are saved while it records.
    nonisolated func recordVideo(_ record: @Sendable (URL) async throws -> Duration) async throws
      -> ScreenCapture
    {
      let reservation = try await reserveVideo()
      let duration: Duration
      do {
        duration = try await record(reservation.url)
      } catch {
        await abandon(reservation)
        throw error
      }
      return try await seal(reservation, duration: duration)
    }

    /// Writes a PNG and returns it once it is flushed and under its final name.
    func saveScreenshot(_ png: Data) throws -> ScreenCapture {
      let date = now()
      let name = mintName(date, "png")
      let partial = try partialURL(for: name)
      do {
        try png.write(to: partial, options: .withoutOverwriting)
        try seal(partial, as: name)
      } catch {
        try? fileManager.removeItem(at: partial)
        throw error
      }
      return ScreenCapture(fileName: name, kind: .screenshot, createdAt: unixMilliseconds(date))
    }

    /// A hidden file for a video recorder to write into. The video becomes a capture only
    /// through `seal(_:duration:)`.
    func reserveVideo() throws -> VideoReservation {
      let date = now()
      let name = mintName(date, "mp4")
      return VideoReservation(
        fileName: name, url: try partialURL(for: name), createdAt: unixMilliseconds(date))
    }

    func seal(_ reservation: consuming VideoReservation, duration: Duration) throws -> ScreenCapture {
      do {
        try seal(reservation.url, as: reservation.fileName)
      } catch {
        try? fileManager.removeItem(at: reservation.url)
        throw error
      }
      return ScreenCapture(
        fileName: reservation.fileName, kind: .video(duration: duration), createdAt: reservation.createdAt)
    }

    func abandon(_ reservation: consuming VideoReservation) {
      try? fileManager.removeItem(at: reservation.url)
    }

    /// Deletes captures that no transcript will ever own.
    public func discard(_ captures: [ScreenCapture]) {
      for capture in captures { remove(capture.fileName) }
    }

    /// Deletes the files of deleted capture rows, then their trash entries. A crash between the
    /// two leaves the entry, and the next reap finds the file already gone. A file that could
    /// not be deleted keeps its entry, and the reap stops there so the next one retries it.
    func reap() async {
      do {
        while true {
          let names = try await database.captureTrash(limit: 256)
          if names.isEmpty { return }
          let removed = names.filter { remove($0) }
          if removed.isEmpty { return }
          try await database.emptyCaptureTrash(removed)
          if removed.count < names.count { return }
        }
      } catch {
        logger.error("Reaping deleted captures failed: \(String(describing: error), privacy: .private)")
      }
    }

    /// Run at launch, before any capture is taken: reaps the trash, then deletes what a crash
    /// left behind. A database created on this launch knows no captures, so the sweep leaves the
    /// folder alone rather than treat every file as an orphan.
    public func prepare() async {
      do {
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
      } catch {
        logger.error("Creating the captures folder failed: \(String(describing: error), privacy: .private)")
        return
      }
      await reap()
      if database.wasCreated { return }
      await sweep()
    }

    /// Reaps after every delete, whichever code path made it, until the task is cancelled.
    public func watchTrash() async {
      do {
        for try await isEmpty in database.captureTrashIsEmpty() where !isEmpty {
          await reap()
        }
      } catch {
        logger.error("Watching deleted captures failed: \(String(describing: error), privacy: .private)")
      }
    }

    private func sweep() async {
      let entries: [URL]
      do {
        entries = try fileManager.contentsOfDirectory(
          at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
      } catch {
        logger.error("Listing captures failed: \(String(describing: error), privacy: .private)")
        return
      }
      let cutoff = now().addingTimeInterval(-Self.orphanAge)
      var candidates: [String] = []
      for url in entries {
        let name = url.lastPathComponent
        if name.hasPrefix("."), name.hasSuffix(Self.partialSuffix) {
          try? fileManager.removeItem(at: url)
          continue
        }
        guard Self.isCaptureName(name),
          let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate,
          modified < cutoff
        else { continue }
        candidates.append(name)
      }
      guard !candidates.isEmpty else { return }
      do {
        let saved = try await database.savedCaptures(among: candidates)
        for name in candidates where !saved.contains(name) { remove(name) }
      } catch {
        logger.error("Sweeping captures failed: \(String(describing: error), privacy: .private)")
      }
    }

    private func partialURL(for name: String) throws -> URL {
      try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
      return folder.appending(path: ".\(name)\(Self.partialSuffix)")
    }

    /// Flushes the file to the disk, renames it into place, then flushes the folder so the
    /// rename survives a power loss.
    private func seal(_ partial: URL, as name: String) throws {
      try Self.fullSync(partial, flags: O_RDONLY)
      let target = folder.appending(path: name)
      guard renamex_np(partial.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
      try Self.fullSync(folder, flags: O_RDONLY | O_DIRECTORY)
    }

    private static func fullSync(_ url: URL, flags: Int32) throws {
      let descriptor = open(url.path, flags | O_NOFOLLOW)
      guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      defer { close(descriptor) }
      guard fcntl(descriptor, F_FULLFSYNC) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
    }

    /// Names come from the database, so only the store's own format is ever joined to the folder:
    /// a name with a slash or `..` can never reach a file outside it.
    /// True when the file is gone, whether this call deleted it or it was already missing.
    @discardableResult private func remove(_ name: String) -> Bool {
      guard Self.isCaptureName(name) else {
        logger.fault("Refused to delete a capture with a malformed name")
        return true
      }
      do {
        try fileManager.removeItem(at: folder.appending(path: name))
      } catch CocoaError.fileNoSuchFile {
      } catch {
        logger.error("Deleting a capture failed: \(String(describing: error), privacy: .private)")
        return false
      }
      return true
    }

    public nonisolated static func isCaptureName(_ name: String) -> Bool {
      name.wholeMatch(of: /[0-9]{8}-[0-9]{6}-[0-9]{3}-[0-9a-f]{12}\.(png|mp4)/) != nil
    }

    /// `20261207-140322-123-9f3a1c0b44e2.png`: UTC, sortable by time, unique by the random suffix.
    nonisolated static func mintName(_ date: Date, _ fileExtension: String) -> String {
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = .gmt
      let milliseconds = unixMilliseconds(date)
      let parts = calendar.dateComponents(
        [.year, .month, .day, .hour, .minute, .second],
        from: Date(
          timeIntervalSince1970: Double(milliseconds.quotientAndRemainder(dividingBy: 1000).quotient)))
      let stamp = String(
        format: "%04d%02d%02d-%02d%02d%02d-%03d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
        parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0, Int(milliseconds % 1000))
      let random = (0..<6).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
      return "\(stamp)-\(random).\(fileExtension)"
    }
  }

  /// A video being recorded into a hidden file. Noncopyable, so it is sealed or abandoned once.
  struct VideoReservation: ~Copyable, Sendable {
    let fileName: String
    /// Where the recorder writes. Not the capture's path: that exists only after sealing.
    let url: URL
    let createdAt: Int64
  }
#endif
