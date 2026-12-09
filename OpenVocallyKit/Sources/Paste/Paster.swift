import AppKit
import ApplicationServices
import DictationCore
import os

private let latencySignposter = OSSignposter(subsystem: "com.openvocally.app", category: "latency")

public enum PasteFailure: Error, Sendable, Equatable {
  case accessibilityNotGranted
  /// Both attempts failed to build the Cmd+V events.
  case keystrokeFailed
  #if FEATURE_CAPTURE
    /// Another app came to the front between two pastes of one dictation; the rest is dropped.
    case targetChanged
    /// Someone copied between two pastes of one dictation; the rest is dropped and their copy kept.
    case clipboardChanged
  #endif
}

public enum PasteOutcome: Sendable, Equatable {
  /// `at` is when the Cmd+V key-down was posted, the end of LB-02.
  case pasted(target: TargetApp?, at: HostTime)
  /// Dictation only: no text field took the paste, so the transcript stays on the clipboard
  /// for the user's own ⌘V. Finish with `completeManualPaste` or `abandonManualPaste`.
  case needsManualPaste
  case failed(PasteFailure)
}

public enum ManualPasteResult: Sendable, Equatable {
  /// The clipboard is restored 900 ms later.
  case pasted(target: TargetApp?)
  /// Focus was still outside a text field, so the window stays open.
  case notInTextField
  /// The window is over: it already closed, or someone copied since our write, so that ⌘V
  /// pasted their copy.
  case ended
}

public enum PasteKind: Sendable {
  case dictation
  case pasteLast

  var restoreDelay: Duration {
    switch self {
    case .dictation: .milliseconds(420)
    case .pasteLast: .milliseconds(700)
    }
  }
}

private let logger = Logger(subsystem: "com.openvocally.app", category: "paste")

/// Pastes through the clipboard and restores it afterwards. One paste at a time; a new paste
/// first completes the previous one's pending restore.
public actor Paster {
  static let retryDelay: Duration = .milliseconds(200)

  private let pasteboard: any Pasteboard
  private let keystroke: any PasteKeystroke
  private let isTrusted: @Sendable () -> Bool
  private let frontmostApp: @Sendable () -> TargetApp?
  private let sleep: @Sendable (Duration) async -> Void
  #if FEATURE_CAPTURE
    private let frontmostProcess: @Sendable () -> pid_t?
    private let now: @Sendable () -> ContinuousClock.Instant
  #endif
  static let manualRestoreDelay: Duration = .milliseconds(900)

  private let focusedField: @Sendable () -> FocusedField
  /// Open from our first write until its restore, so a quit mid-paste still restores.
  private var open: ClipboardTransaction?
  /// Set while `open` waits for the user's ⌘V.
  private var awaitingManualPaste = false
  private var restoreTimer: Task<Void, Never>?

  public init() {
    let frontmostApp: @Sendable () -> TargetApp? = {
      NSWorkspace.shared.frontmostApplication.map {
        TargetApp(name: $0.localizedName, bundleIdentifier: $0.bundleIdentifier)
      }
    }
    #if FEATURE_CAPTURE
      self.init(
        pasteboard: SystemPasteboard(), keystroke: CGPasteKeystroke(), isTrusted: { AXIsProcessTrusted() },
        frontmostApp: frontmostApp,
        frontmostProcess: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        focusedField: { FocusedField(FocusProbe.read()) }, sleep: { try? await Task.sleep(for: $0) })
    #else
      self.init(
        pasteboard: SystemPasteboard(), keystroke: CGPasteKeystroke(), isTrusted: { AXIsProcessTrusted() },
        frontmostApp: frontmostApp, focusedField: { FocusedField(FocusProbe.read()) },
        sleep: { try? await Task.sleep(for: $0) })
    #endif
  }

  #if DEBUG
    /// Harnesses only: pastes into one process by its pid, whatever app is frontmost, and
    /// skips the Accessibility and focus checks, which read the frontmost app.
    public init(postingTo pid: pid_t) {
      self.init(
        pasteboard: SystemPasteboard(), keystroke: CGPasteKeystroke(target: pid), isTrusted: { true },
        frontmostApp: { nil }, sleep: { try? await Task.sleep(for: $0) })
    }
  #endif

  #if FEATURE_CAPTURE
    init(
      pasteboard: some Pasteboard, keystroke: some PasteKeystroke,
      isTrusted: @escaping @Sendable () -> Bool,
      frontmostApp: @escaping @Sendable () -> TargetApp?,
      frontmostProcess: @escaping @Sendable () -> pid_t? = { nil },
      focusedField: @escaping @Sendable () -> FocusedField = { .unknown },
      sleep: @escaping @Sendable (Duration) async -> Void,
      now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
      self.frontmostProcess = frontmostProcess
      self.now = now
      self.focusedField = focusedField
      self.pasteboard = pasteboard
      self.keystroke = keystroke
      self.isTrusted = isTrusted
      self.frontmostApp = frontmostApp
      self.sleep = sleep
    }
  #else
    init(
      pasteboard: some Pasteboard, keystroke: some PasteKeystroke,
      isTrusted: @escaping @Sendable () -> Bool,
      frontmostApp: @escaping @Sendable () -> TargetApp?,
      focusedField: @escaping @Sendable () -> FocusedField = { .unknown },
      sleep: @escaping @Sendable (Duration) async -> Void
    ) {
      self.focusedField = focusedField
      self.pasteboard = pasteboard
      self.keystroke = keystroke
      self.isTrusted = isTrusted
      self.frontmostApp = frontmostApp
      self.sleep = sleep
    }
  #endif

  public func paste(_ transcript: Transcript, kind: PasteKind = .dictation) async -> PasteOutcome {
    let start = HostTime.now()
    guard isTrusted() else { return .failed(.accessibilityNotGranted) }
    flushPendingRestore()
    let target = frontmostApp()
    open = ClipboardTransaction.begin(on: pasteboard, writing: transcript.text)
    if kind == .dictation, focusedField() == .noTextField {
      awaitingManualPaste = true
      return .needsManualPaste
    }
    var keyStart = HostTime.now()
    if kind == .dictation {
      let ms = keyStart.milliseconds(since: start)
      latencySignposter.emitEvent(
        "LB-02-pasteSetup", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
    }
    let posted = await postCommandV {
      keyStart = HostTime.now()
      guard var transaction = open, transaction.rewrite(on: pasteboard) else {
        open = nil
        return false
      }
      open = transaction
      return true
    }
    if let at = posted {
      if kind == .dictation {
        let ms = at.milliseconds(since: keyStart)
        latencySignposter.emitEvent(
          "LB-02-keyPost", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
      }
      scheduleRestore(after: kind.restoreDelay)
      return .pasted(target: target, at: at)
    }
    if kind == .dictation, open != nil {
      awaitingManualPaste = true
      return .needsManualPaste
    }
    flushPendingRestore()
    return .failed(.keystrokeFailed)
  }

  /// Posts Cmd+V, and once more after `retryDelay` when building the events failed.
  /// `rewrite` runs before the second attempt; false gives up without it.
  private func postCommandV(rewrite: () -> Bool) async -> HostTime? {
    for attempt in 1...2 {
      if attempt == 2 {
        await sleep(Self.retryDelay)
        guard rewrite() else { return nil }
      }
      if let at = await keystroke.postCommandV() { return at }
      logger.error("Cmd+V attempt \(attempt, privacy: .public) failed")
    }
    return nil
  }

  #if FEATURE_CAPTURE
    /// Without a read the next paste goes ahead after this long, so an app that takes no image
    /// costs at most this per capture.
    static let readTimeout: Duration = .milliseconds(1500)
    static let readTick: Duration = .milliseconds(10)
    /// After the first read, how long the target may go without reading another type before the
    /// paste counts as consumed. Apps read several types of one item.
    static let readSettle: Duration = .milliseconds(100)
    /// The settle after a read of the file URL alone. The target then loads the file and inserts
    /// it after the read: Safari read a screenshot's URL 85 ms after its Cmd+V, then dropped it
    /// when the next Cmd+V came 150 ms later.
    static let fileReadSettle: Duration = .milliseconds(400)
    /// After an unread capture, how long the rest waits for the queued Cmd+V before its own, and
    /// then stays on the clipboard: Safari ran queued Cmd+Vs into a plain textarea over 3 s
    /// late, and a late one must not paste the restored clipboard.
    static let lateReadTimeout: Duration = .seconds(3)

    /// Pastes every capture in its own paste, then the text. Each item stays on the clipboard
    /// until the target read it, and the clipboard is restored once the text was read. With no
    /// text field focused only the text goes through the manual paste window; the captures stay
    /// saved and are not pasted. The sequence stops when another app comes to the front or
    /// someone copies between two pastes.
    public func paste(
      _ attachments: [PasteAttachment], then transcript: Transcript, kind: PasteKind = .dictation
    ) async -> PasteOutcome {
      guard !attachments.isEmpty else { return await paste(transcript, kind: kind) }
      guard isTrusted() else { return .failed(.accessibilityNotGranted) }
      if focusedField() == .noTextField {
        logger.notice("No text field: \(attachments.count, privacy: .public) captures stay saved, unpasted")
        return await paste(transcript, kind: kind)
      }
      flushPendingRestore()
      let target = frontmostApp()
      let process = frontmostProcess()
      let plan = PastePlan(
        attachments, then: transcript.text, for: PasteTarget(bundleIdentifier: target?.bundleIdentifier))
      let saved = pasteboard.readItems()
      var index = plan.indices.lowerBound
      var lastPost: HostTime?
      var unread: Int?
      while index < plan.indices.upperBound {
        guard frontmostProcess() == process else {
          logger.notice("Frontmost app changed before paste \(index, privacy: .public); the rest is dropped")
          flushPendingRestore()
          return .failed(.targetChanged)
        }
        guard let item = unread.map(plan.remainder(from:)) ?? plan.item(at: index)
        else {
          index += 1
          continue
        }
        let reads = PasteboardReads()
        let write = {
          self.open = .observed(
            saved: saved, ownedChangeCount: self.pasteboard.replaceObserved(with: item, reads: reads))
        }
        write()
        // The unread paste's Cmd+V may still be queued in the target: Safari ran it in a plain
        // textarea seconds late. Let that Cmd+V take the rest, so no second one duplicates it.
        if unread != nil, let at = lastPost, let transaction = open {
          if await awaitRead(reads, step: index, since: at, timeout: Self.lateReadTimeout) {
            restoreIfOpen(transaction)
            return .pasted(target: target, at: at)
          }
          guard transaction.isCurrent(on: pasteboard) else {
            logger.notice("Clipboard changed during the late wait; the rest is dropped")
            open = nil
            return .failed(.clipboardChanged)
          }
          if Task.isCancelled {
            flushPendingRestore()
            return .pasted(target: target, at: at)
          }
          guard frontmostProcess() == process else {
            logger.notice("Frontmost app changed during the late wait; the rest is dropped")
            flushPendingRestore()
            return .failed(.targetChanged)
          }
        }
        let posted = await postCommandV {
          guard self.open?.isCurrent(on: self.pasteboard) == true else {
            self.open = nil
            return false
          }
          write()
          return true
        }
        guard let at = posted, let transaction = open else {
          if open == nil {
            logger.notice("Clipboard changed before a capture paste retry; the rest is dropped")
            return .failed(.clipboardChanged)
          }
          flushPendingRestore()
          return .failed(.keystrokeFailed)
        }
        lastPost = at
        if index == plan.indices.last {
          let timeout = unread != nil ? Self.lateReadTimeout : Self.readTimeout
          restoreTimer = Task {
            await self.awaitRead(reads, step: index, since: at, timeout: timeout)
            guard !Task.isCancelled else { return }
            self.restoreIfOpen(transaction)
          }
          return .pasted(target: target, at: at)
        }
        let read = await awaitRead(reads, step: index, since: at, timeout: Self.readTimeout)
        guard transaction.isCurrent(on: pasteboard) else {
          logger.notice("Clipboard changed during the capture paste; the rest is dropped")
          open = nil
          return .failed(.clipboardChanged)
        }
        if Task.isCancelled {
          flushPendingRestore()
          return .pasted(target: target, at: at)
        }
        if read {
          index += 1
        } else {
          logger.notice("Paste \(index, privacy: .public) unread; the rest goes as paths and text")
          unread = index
          index = plan.indices.upperBound - 1
        }
      }
      return .failed(.keystrokeFailed)
    }

    /// Polls every `readTick` against wall-clock deadlines: under load a 10 ms sleep can take far
    /// longer, so counting ticks overshot the timeout and cut the settle short. The settle ends
    /// `readTimeout` after the first read at the latest, so a target that keeps reading cannot
    /// hold the rest of the paste.
    @discardableResult
    private func awaitRead(
      _ reads: PasteboardReads, step: Int, since posted: HostTime, timeout: Duration
    ) async -> Bool {
      let deadline = now() + timeout
      while reads.read.isEmpty {
        guard !Task.isCancelled else { return false }
        guard now() < deadline else {
          logger.notice("Paste \(step, privacy: .public) unread after \(timeout, privacy: .public)")
          return false
        }
        await sleep(Self.readTick)
      }
      let ms = HostTime.now().milliseconds(since: posted)
      var seen = reads.read.count
      var lastRead = now()
      let settleDeadline = lastRead + Self.readTimeout
      while !Task.isCancelled, now() < settleDeadline {
        let fileOnly = reads.read.allSatisfy { $0 == PastePlan.fileURL || $0 == PastePlan.filenames }
        if now() - lastRead >= (fileOnly ? Self.fileReadSettle : Self.readSettle) { break }
        await sleep(Self.readTick)
        if reads.read.count != seen {
          seen = reads.read.count
          lastRead = now()
        }
      }
      logger.notice(
        "Paste \(step, privacy: .public) read after \(ms, format: .fixed(precision: 0), privacy: .public) ms: \(reads.read.joined(separator: ","), privacy: .public)"
      )
      return true
    }
  #endif

  /// The user pressed ⌘V in the manual paste window. The keystroke already reached the app.
  public func completeManualPaste() -> ManualPasteResult {
    guard awaitingManualPaste, let transaction = open else { return .ended }
    guard transaction.isCurrent(on: pasteboard) else {
      awaitingManualPaste = false
      open = nil
      return .ended
    }
    if focusedField() == .noTextField { return .notInTextField }
    awaitingManualPaste = false
    scheduleRestore(after: Self.manualRestoreDelay)
    return .pasted(target: frontmostApp())
  }

  /// Closes the manual paste window without a paste and restores the clipboard now.
  public func abandonManualPaste() {
    guard awaitingManualPaste else { return }
    flushPendingRestore()
  }

  /// Restores the open transaction now, whether its paste is still in flight or its timer
  /// is pending. The app calls it on quit.
  public func flushPendingRestore() {
    awaitingManualPaste = false
    restoreTimer?.cancel()
    restoreTimer = nil
    guard let transaction = open else { return }
    open = nil
    if transaction.restore(on: pasteboard) == .skippedBecauseChanged {
      logger.notice("Clipboard changed after the paste; restore skipped")
    }
  }

  /// Test hook: waits until a scheduled restore has run or been flushed.
  func waitForPendingRestore() async {
    await restoreTimer?.value
  }

  private func scheduleRestore(after delay: Duration) {
    guard let transaction = open else { return }
    let sleep = self.sleep
    restoreTimer = Task {
      await sleep(delay)
      guard !Task.isCancelled else { return }
      self.restoreIfOpen(transaction)
    }
  }

  private func restoreIfOpen(_ transaction: ClipboardTransaction) {
    // Each write gets a fresh change count, so it identifies the transaction.
    guard open?.ownedChangeCount == transaction.ownedChangeCount else { return }
    restoreTimer = nil
    flushPendingRestore()
  }
}
