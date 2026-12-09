#if FEATURE_CAPTURE
  import DictationCore
  import Foundation
  import Synchronization
  import Testing

  @testable import Paste

  struct PastePlanTests {
    private let shot = PasteAttachment(
      file: URL(filePath: "/Users/a/Library/Application Support/C/1.png"), kind: .image)
    private let clip = PasteAttachment(file: URL(filePath: "/c/2.mov"), kind: .video)
    private let png = Data([0x89, 0x50])

    private func text(_ item: PasteboardItemSnapshot) -> String? {
      item.representations.first { $0.type == PasteboardMarker.plainText }.map {
        String(decoding: $0.data, as: UTF8.self)
      }
    }

    @Test func `a GUI app gets each image as PNG and file URL, then the text`() {
      let items = PastePlan([shot, shot], then: "hi", for: .gui, read: { _ in png }).items
      #expect(items.count == 3)
      for item in items.prefix(2) {
        #expect(item.representations.map(\.type).prefix(2) == ["public.png", "public.file-url"])
        #expect(item.representations[0].data == png)
        #expect(text(item) == nil)
      }
      #expect(text(items[2]) == "hi")
    }

    @Test func `a GUI app gets a video as its file URL alone`() {
      let items = PastePlan([clip], then: "hi", for: .gui, read: { _ in png }).items
      #expect(items[0].representations.first?.type == "public.file-url")
      #expect(!items[0].representations.contains { $0.type == "public.png" })
      let paths = items[0].representations.first { $0.type == "NSFilenamesPboardType" }?.data
      #expect(
        paths.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String] } == [
          "/c/2.mov"
        ])
    }

    @Test func `a terminal gets each escaped path alone, then the text`() {
      let items = PastePlan([shot, clip], then: "hi", for: .path, read: { _ in nil }).items
      #expect(
        items.compactMap(text) == [
          #"/Users/a/Library/Application\ Support/C/1.png"#, " /c/2.mov", " hi",
        ])
    }

    @Test func `an app that rejects a video gets its path as text and keeps screenshots as files`() {
      let items = PastePlan([shot, clip, clip], then: "hi", for: .guiVideoPath, read: { _ in png }).items
      #expect(items[0].representations.map(\.type).prefix(2) == ["public.png", "public.file-url"])
      #expect(items.dropFirst().compactMap(text) == ["/c/2.mov", " /c/2.mov", " hi"])
    }

    @Test func `the reject-video list picks the video-path target and terminals stay path targets`() {
      let rejecting: Set<String> = ["com.example.NoVideo", "com.apple.Terminal"]
      #expect(
        PasteTarget(bundleIdentifier: "com.example.NoVideo", rejectingVideo: rejecting) == .guiVideoPath)
      #expect(PasteTarget(bundleIdentifier: "com.apple.Terminal", rejectingVideo: rejecting) == .path)
      #expect(PasteTarget(bundleIdentifier: "com.apple.Safari", rejectingVideo: rejecting) == .gui)
      #expect(PasteTarget(bundleIdentifier: nil, rejectingVideo: rejecting) == .gui)
      #expect(PasteTarget.rejectsVideoBundleIdentifiers.isDisjoint(with: PasteTarget.pathBundleIdentifiers))
    }

    @Test func `an unreadable image is left out`() {
      #expect(PastePlan([shot], then: "hi", for: .gui, read: { _ in nil }).items.count == 1)
    }

    @Test func `terminals are told apart by bundle id and the rest are GUI apps`() {
      #expect(PasteTarget(bundleIdentifier: "com.apple.Terminal") == .path)
      #expect(PasteTarget(bundleIdentifier: "com.mitchellh.ghostty") == .path)
      #expect(PasteTarget(bundleIdentifier: "com.apple.Safari") == .gui)
      #expect(PasteTarget(bundleIdentifier: nil) == .gui)
    }

    @Test(arguments: [
      "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92",
      "com.exafunction.windsurf", "dev.zed.Zed",
    ])
    func `editors that host terminals get paths`(bundle: String) {
      #expect(PasteTarget(bundleIdentifier: bundle) == .path)
    }

    @Test func `a capture in the default data folder is escaped as a Finder drag escapes it`() {
      let file = URL(
        filePath:
          "/Users/a/Library/Application Support/com.openvocally.app.debug/Captures/Shot 2026-12-09 at 10.00.00.png"
      )
      #expect(
        PastePlan.shellEscaped(file.path)
          == #"/Users/a/Library/Application\ Support/com.openvocally.app.debug/Captures/Shot\ 2026-12-09\ at\ 10.00.00.png"#
      )
    }

    @Test func `each capture's file is read only when its paste comes`() {
      let plan = PastePlan([shot, shot], then: "hi", for: .gui, read: { _ in Data([1]) })
      #expect(plan.indices == 0..<3)
      #expect(plan.item(at: 2) == ClipboardTransaction.ownedItem("hi"))
    }
  }

  struct CapturePasteTests {
    private let previous = item(("public.utf8-plain-text", "before"))

    private func files(_ count: Int) throws -> [PasteAttachment] {
      let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      return try (1...count).map { index in
        let url = folder.appending(path: "\(index).png")
        try Data([UInt8(index)]).write(to: url)
        return PasteAttachment(file: url, kind: .image)
      }
    }

    private func paster(
      _ board: FakePasteboard, _ keys: FakeKeystroke, bundle: String, log: SleepLog,
      process: @escaping @Sendable () -> pid_t? = { 7 }, field: FocusedField = .unknown
    ) -> Paster {
      Paster(
        pasteboard: board, keystroke: keys, isTrusted: { true },
        frontmostApp: { TargetApp(name: "T", bundleIdentifier: bundle) }, focusedField: { field },
        sleep: log.instant, environment: Paster.Environment(frontmostProcess: process, now: log.now))
    }

    @Test func `captures go first, one paste each, then the text, and the clipboard is restored`()
      async throws
    {
      let board = FakePasteboard(items: [previous])
      let keys = FakeKeystroke(results: [], onPost: { board.targetReads() })
      let paster = paster(board, keys, bundle: "com.apple.Safari", log: SleepLog())
      let outcome = await paster.paste(try files(3), then: try #require(Transcript("hello")))
      guard case .pasted = outcome else {
        Issue.record("expected a paste, got \(outcome)")
        return
      }
      await paster.waitForPendingRestore()
      #expect(keys.attempts == 4)
      let writes = board.writes.map(\.items)
      #expect(writes.count == 5)
      #expect(writes.prefix(3).allSatisfy { $0.count == 1 && $0[0].representations[0].type == "public.png" })
      #expect(writes[0][0].representations[0].data == Data([1]))
      #expect(writes[2][0].representations[0].data == Data([3]))
      #expect(writes[3] == [ClipboardTransaction.ownedItem("hello")])
      #expect(board.items == [previous])
    }

    @Test func `with every capture file gone, paste-last pastes the text alone as paste-last`()
      async throws
    {
      let board = FakePasteboard(items: [previous])
      let keys = FakeKeystroke(results: [], onPost: { board.targetReads() })
      let paster = paster(board, keys, bundle: "com.apple.Safari", log: SleepLog(), field: .noTextField)
      let outcome = await paster.paste([], then: try #require(Transcript("hello")), kind: .pasteLast)
      guard case .pasted = outcome else {
        Issue.record("expected a paste, got \(outcome)")
        return
      }
      await paster.waitForPendingRestore()
      #expect(keys.attempts == 1)
      #expect(board.items == [previous])
    }

    @Test func `with no text field, paste-last with captures pastes the text as paste-last`()
      async throws
    {
      let board = FakePasteboard(items: [previous])
      let keys = FakeKeystroke(results: [], onPost: { board.targetReads() })
      let paster = paster(board, keys, bundle: "com.apple.Safari", log: SleepLog(), field: .noTextField)
      let outcome = await paster.paste(
        try files(2), then: try #require(Transcript("hello")), kind: .pasteLast)
      guard case .pasted = outcome else {
        Issue.record("expected a paste, got \(outcome)")
        return
      }
      #expect(keys.attempts == 1)
    }

    @Test func `each paste waits for the target to read before the next write`() async throws {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let keys = FakeKeystroke(results: [])
      let paster = paster(board, keys, bundle: "com.apple.Terminal", log: log)
      let outcome = await paster.paste(try files(1), then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      guard case .pasted = outcome else {
        Issue.record("an unread paste goes on after the cap, got \(outcome)")
        return
      }
      #expect(keys.attempts == 2)
      #expect(log.elapsed == Paster.readTimeout + Paster.lateReadTimeout * 2)
      #expect(board.items == [previous])
    }

    @Test func `after an unread capture a late Cmd+V takes the rest and no second one is posted`()
      async throws
    {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let keys = FakeKeystroke(results: [])
      let paster = Paster(
        pasteboard: board, keystroke: keys, isTrusted: { true },
        frontmostApp: { TargetApp(name: "T", bundleIdentifier: "com.apple.Safari") },
        sleep: { duration in
          await log.instant(duration)
          if log.elapsed == Paster.readTimeout + .seconds(2) { board.targetReads() }
        }, environment: Paster.Environment(frontmostProcess: { 7 }, now: log.now))
      let attachments = try files(2)
      let outcome = await paster.paste(attachments, then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      guard case .pasted = outcome else {
        Issue.record("expected a paste, got \(outcome)")
        return
      }
      #expect(keys.attempts == 1)
      let paths = attachments.map { PastePlan.shellEscaped($0.file.path) }
      #expect(
        board.writes.map(\.items).dropLast().last == [
          ClipboardTransaction.ownedItem(paths.joined(separator: " ") + " hello")
        ])
      #expect(board.items == [previous])
    }

    @Test func `after an unread capture the clipboard is kept until a late read of the rest`() async throws {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let restoredEarly = Mutex(false)
      let keys = FakeKeystroke(results: [])
      let lateRead = Paster.readTimeout + Paster.lateReadTimeout + .seconds(2)
      let paster = Paster(
        pasteboard: board, keystroke: keys, isTrusted: { true },
        frontmostApp: { TargetApp(name: "T", bundleIdentifier: "com.apple.Safari") },
        sleep: { duration in
          await log.instant(duration)
          if log.elapsed < lateRead, board.items == [previous] { restoredEarly.withLock { $0 = true } }
          if log.elapsed == lateRead { board.targetReads() }
        }, environment: Paster.Environment(frontmostProcess: { 7 }, now: log.now))
      _ = await paster.paste(try files(1), then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      #expect(keys.attempts == 2)
      #expect(!restoredEarly.withLock { $0 })
      #expect(log.elapsed == lateRead + Paster.readSettle)
      #expect(board.items == [previous])
    }

    private func lateWaitPaster(
      _ board: FakePasteboard, _ keys: FakeKeystroke, process: @escaping @Sendable () -> pid_t? = { 7 },
      during event: @escaping @Sendable () -> Void
    ) -> Paster {
      let log = SleepLog()
      return Paster(
        pasteboard: board, keystroke: keys, isTrusted: { true },
        frontmostApp: { TargetApp(name: "T", bundleIdentifier: "com.apple.Safari") },
        sleep: { duration in
          await log.instant(duration)
          if log.elapsed == Paster.readTimeout + .seconds(1) { event() }
        }, environment: Paster.Environment(frontmostProcess: process, now: log.now))
    }

    @Test func `another app coming to the front during the late wait posts no Cmd+V`() async throws {
      let board = FakePasteboard(items: [previous])
      let front = Mutex<pid_t>(7)
      let keys = FakeKeystroke(results: [])
      let paster = lateWaitPaster(
        board, keys, process: { front.withLock { $0 } }, during: { front.withLock { $0 = 8 } })
      let outcome = await paster.paste(try files(1), then: try #require(Transcript("hello")))
      #expect(outcome == .failed(.targetChanged))
      #expect(keys.attempts == 1)
      #expect(board.items == [previous])
    }

    @Test func `a copy during the late wait posts no Cmd+V and keeps the copy`() async throws {
      let board = FakePasteboard(items: [previous])
      let keys = FakeKeystroke(results: [])
      let paster = lateWaitPaster(board, keys) { board.userCopies("mine") }
      let outcome = await paster.paste(try files(1), then: try #require(Transcript("hello")))
      #expect(outcome == .failed(.clipboardChanged))
      #expect(keys.attempts == 1)
      #expect(board.items == [item((PasteboardMarker.plainText, "mine"))])
    }

    @Test func `a cancel during the late wait posts no Cmd+V and restores the clipboard`() async throws {
      let board = FakePasteboard(items: [previous])
      let keys = FakeKeystroke(results: [])
      let paster = lateWaitPaster(board, keys) { withUnsafeCurrentTask { $0?.cancel() } }
      let attachments = try files(1)
      await Task { _ = await paster.paste(attachments, then: try! #require(Transcript("hello"))) }.value
      await paster.waitForPendingRestore()
      #expect(keys.attempts == 1)
      #expect(board.items == [previous])
    }

    @Test func `the restore waits until the text was read`() async throws {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let keys = FakeKeystroke(results: [], onPost: { board.targetReads() })
      let paster = paster(board, keys, bundle: "com.apple.Terminal", log: log)
      _ = await paster.paste(try files(2), then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      #expect(log.elapsed == Paster.readSettle * 3)
      #expect(board.items == [previous])
    }

    @Test func `a target that reads only the file URL gets the longer settle`() async throws {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let keys = FakeKeystroke(
        results: [], onPost: { board.targetReads(only: ["public.file-url", PasteboardMarker.plainText]) })
      let paster = paster(board, keys, bundle: "com.apple.Safari", log: log)
      _ = await paster.paste(try files(2), then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      #expect(log.elapsed == Paster.fileReadSettle * 2 + Paster.readSettle)
    }

    @Test func `the read timeout counts wall-clock time when sleeps overrun`() async throws {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog(stretch: 25)
      let keys = FakeKeystroke(results: [])
      let paster = paster(board, keys, bundle: "com.apple.Terminal", log: log)
      _ = await paster.paste(try files(1), then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      let ticks = Int((Paster.readTimeout + Paster.lateReadTimeout * 2) / (Paster.readTick * 25))
      #expect(log.recorded.filter { $0 == Paster.readTick }.count == ticks)
    }

    @Test func `a late second read restarts the settle from that read`() async throws {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let late = Mutex(0)
      let keys = FakeKeystroke(
        results: [], onPost: { board.targetReads(only: ["public.file-url", PasteboardMarker.plainText]) })
      let paster = Paster(
        pasteboard: board, keystroke: keys, isTrusted: { true },
        frontmostApp: { TargetApp(name: "T", bundleIdentifier: "com.apple.Safari") },
        sleep: { duration in
          await log.instant(duration)
          if log.elapsed == .milliseconds(350), late.withLock({ $0 == 0 }) {
            late.withLock { $0 = 1 }
            board.targetReads(only: ["public.png"])
          }
        }, environment: Paster.Environment(frontmostProcess: { 7 }, now: log.now))
      _ = await paster.paste(try files(1), then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      #expect(log.elapsed == .milliseconds(350) + Paster.readSettle + Paster.readSettle)
    }

    @Test func `a target that keeps reading is capped at the read timeout from its first read`()
      async throws
    {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let keys = FakeKeystroke(results: [], onPost: { board.targetReads() })
      let paster = Paster(
        pasteboard: board, keystroke: keys, isTrusted: { true },
        frontmostApp: { TargetApp(name: "T", bundleIdentifier: "com.apple.Safari") },
        sleep: { duration in
          await log.instant(duration)
          board.targetReads(only: ["public.png"])
        }, environment: Paster.Environment(frontmostProcess: { 7 }, now: log.now))
      let outcome = await paster.paste(try files(1), then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      guard case .pasted = outcome else {
        Issue.record("expected a paste, got \(outcome)")
        return
      }
      #expect(log.elapsed == Paster.readTimeout + Paster.readSettle)
      #expect(board.items == [previous])
    }

    @Test func `a cancelled paste stops waiting for the read`() async throws {
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let ticks = Mutex(0)
      let keys = FakeKeystroke(results: [])
      let paster = Paster(
        pasteboard: board, keystroke: keys, isTrusted: { true },
        frontmostApp: { TargetApp(name: "T", bundleIdentifier: "com.apple.Terminal") },
        sleep: { duration in
          await log.instant(duration)
          let tick = ticks.withLock {
            $0 += 1
            return $0
          }
          if tick == 5 { withUnsafeCurrentTask { $0?.cancel() } }
        }, environment: Paster.Environment(frontmostProcess: { 7 }, now: log.now))
      let attachments = try files(2)
      await Task { _ = await paster.paste(attachments, then: try! #require(Transcript("hello"))) }.value
      await paster.waitForPendingRestore()
      #expect(log.elapsed < Paster.readTimeout * 2)
      #expect(board.items == [previous])
    }

    @Test func `screenshots and a video paste in pick order, the video as its file URL`() async throws {
      let shots = try files(2)
      let video = PasteAttachment(
        file: shots[0].file.deletingLastPathComponent().appending(path: "2.mp4"), kind: .video)
      let board = FakePasteboard(items: [previous])
      let log = SleepLog()
      let keys = FakeKeystroke(results: [], onPost: { board.targetReads() })
      let paster = paster(board, keys, bundle: "com.apple.Safari", log: log)
      let outcome = await paster.paste([shots[0], video, shots[1]], then: try #require(Transcript("hello")))
      await paster.waitForPendingRestore()
      guard case .pasted = outcome else {
        Issue.record("expected a paste, got \(outcome)")
        return
      }
      let writes = board.writes.map(\.items).prefix(4)
      #expect(
        writes.map { $0[0].representations[0].type } == [
          "public.png", "public.file-url", "public.png", PasteboardMarker.plainText,
        ])
      #expect(writes[1][0].representations[0].data == Data(video.file.absoluteString.utf8))
      #expect(writes[2][0].representations[0].data == Data([2]))
      #expect(board.items == [previous])

      let terminalBoard = FakePasteboard(items: [previous])
      let terminalKeys = FakeKeystroke(results: [], onPost: { terminalBoard.targetReads() })
      let terminal = self.paster(terminalBoard, terminalKeys, bundle: "com.apple.Terminal", log: SleepLog())
      _ = await terminal.paste([shots[0], video, shots[1]], then: try #require(Transcript("hello")))
      await terminal.waitForPendingRestore()
      let texts = terminalBoard.writes.prefix(4).map {
        String(decoding: $0.items[0].representations[0].data, as: UTF8.self)
      }
      #expect(texts.dropFirst().first == " " + PastePlan.shellEscaped(video.file.path))
      #expect(texts.last == " hello")
    }

    @Test func `a copy during the captures stops the paste and keeps the copy`() async throws {
      let board = FakePasteboard(items: [previous])
      let keys = FakeKeystroke(results: [], onPost: { board.userCopies("mine") })
      let paster = paster(board, keys, bundle: "com.apple.Safari", log: SleepLog())
      let outcome = await paster.paste(try files(2), then: try #require(Transcript("hello")))
      #expect(outcome == .failed(.clipboardChanged))
      #expect(keys.attempts == 1)
      #expect(board.items == [item((PasteboardMarker.plainText, "mine"))])
    }

    @Test func `another app coming to the front stops the paste and restores the clipboard`() async throws {
      let board = FakePasteboard(items: [previous])
      let front = Mutex<pid_t>(7)
      let keys = FakeKeystroke(
        results: [],
        onPost: {
          board.targetReads()
          front.withLock { $0 = 8 }
        })
      let paster = paster(
        board, keys, bundle: "com.apple.Safari", log: SleepLog(), process: { front.withLock { $0 } })
      let outcome = await paster.paste(try files(2), then: try #require(Transcript("hello")))
      #expect(outcome == .failed(.targetChanged))
      #expect(keys.attempts == 1)
      #expect(board.items == [previous])
    }

    @Test func `a keystroke failure mid-sequence fails and restores the clipboard`() async throws {
      let board = FakePasteboard(items: [previous])
      let keys = FakeKeystroke(results: [true, false, false], onPost: { board.targetReads() })
      let paster = paster(board, keys, bundle: "com.apple.Safari", log: SleepLog())
      let outcome = await paster.paste(try files(2), then: try #require(Transcript("hello")))
      #expect(outcome == .failed(.keystrokeFailed))
      #expect(keys.attempts == 3)
      #expect(board.items == [previous])
    }

    @Test func `with no text field the captures stay saved and only the text waits for a manual paste`()
      async throws
    {
      let board = FakePasteboard(items: [previous])
      let keys = FakeKeystroke(results: [])
      let paster = paster(board, keys, bundle: "com.apple.Safari", log: SleepLog(), field: .noTextField)
      let shots = try files(2)
      let outcome = await paster.paste(shots, then: try #require(Transcript("hello")))
      #expect(outcome == .needsManualPaste)
      #expect(keys.attempts == 0)
      #expect(board.writes.map(\.items) == [[ClipboardTransaction.ownedItem("hello")]])
      #expect(shots.allSatisfy { FileManager.default.fileExists(atPath: $0.file.path) })
    }
  }
#endif
