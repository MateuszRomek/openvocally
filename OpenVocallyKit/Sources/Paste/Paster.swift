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
}

private let logger = Logger(subsystem: "com.openvocally.app", category: "paste")

/// Pastes through the clipboard and restores it afterwards. One paste at a time; a new paste
/// first completes the previous one's pending restore.
public actor Paster {
  static let retryDelay: Duration = .milliseconds(200)

  let pasteboard: any Pasteboard
  private let keystroke: any PasteKeystroke
  let isTrusted: @Sendable () -> Bool
  let frontmostApp: @Sendable () -> TargetApp?
  let sleep: @Sendable (Duration) async -> Void
  let environment: Environment
  static let manualRestoreDelay: Duration = .milliseconds(900)
  /// The restore waits for the target to read the paste, since an app can read it well after
  /// ⌘V (Safari: up to ~830 ms). Unread, the clipboard is restored after this long, and the
  /// next capture paste goes ahead.
  static let readTimeout: Duration = .milliseconds(1500)
  /// How long an unread text paste, or the rest after an unread capture, keeps our item on the
  /// clipboard: under load Safari read a paste after the 1.5 s cap and pasted the restored
  /// clipboard, and it ran queued Cmd+Vs into a textarea over 3 s late.
  public static let lateReadTimeout: Duration = .seconds(3)
  static let readTick: Duration = .milliseconds(10)
  /// After a read, how long the target may go without reading another type before the paste
  /// counts as consumed. Apps read several types, and Safari reads more than once.
  static let readSettle: Duration = .milliseconds(100)

  let focusedField: @Sendable () -> FocusedField
  /// Open from our first write until its restore, so a quit mid-paste still restores.
  var open: ClipboardTransaction?
  /// Set while `open` waits for the user's ⌘V.
  private var awaitingManualPaste = false
  var restoreTimer: Task<Void, Never>?

  public init() {
    let frontmostApp: @Sendable () -> TargetApp? = {
      NSWorkspace.shared.frontmostApplication.map {
        TargetApp(name: $0.localizedName, bundleIdentifier: $0.bundleIdentifier)
      }
    }
    var environment = Environment()
    #if FEATURE_CAPTURE
      environment.frontmostProcess = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    #endif
    self.init(
      pasteboard: SystemPasteboard(), keystroke: CGPasteKeystroke(), isTrusted: { AXIsProcessTrusted() },
      frontmostApp: frontmostApp, focusedField: { FocusedField(FocusProbe.read()) },
      sleep: { try? await Task.sleep(for: $0) }, environment: environment)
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

  /// The clock the read wait polls, and what only a capture paste reads.
  struct Environment: Sendable {
    #if FEATURE_CAPTURE
      var frontmostProcess: @Sendable () -> pid_t? = { nil }
    #endif
    var now: @Sendable () -> ContinuousClock.Instant = { .now }
  }

  init(
    pasteboard: some Pasteboard, keystroke: some PasteKeystroke,
    isTrusted: @escaping @Sendable () -> Bool,
    frontmostApp: @escaping @Sendable () -> TargetApp?,
    focusedField: @escaping @Sendable () -> FocusedField = { .unknown },
    sleep: @escaping @Sendable (Duration) async -> Void,
    environment: Environment = Environment()
  ) {
    self.environment = environment
    self.focusedField = focusedField
    self.pasteboard = pasteboard
    self.keystroke = keystroke
    self.isTrusted = isTrusted
    self.frontmostApp = frontmostApp
    self.sleep = sleep
  }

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
      if let transaction = open {
        scheduleRestoreAfterRead(
          transaction, reads: transaction.reads, step: 0, since: at, timeout: Self.lateReadTimeout)
      }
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
  func postCommandV(rewrite: () -> Bool) async -> HostTime? {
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

  /// Waits up to `timeout` until no paste holds the clipboard. False if one still does.
  public func awaitPendingRestore(timeout: Duration) async -> Bool {
    let deadline = environment.now() + timeout
    while open != nil, environment.now() < deadline {
      await sleep(Self.readTick)
    }
    return open == nil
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

  /// Restores the clipboard once the target read the paste, or after `timeout` unread.
  func scheduleRestoreAfterRead(
    _ transaction: ClipboardTransaction, reads: PasteboardReads, step: Int, since posted: HostTime,
    timeout: Duration
  ) {
    restoreTimer = Task {
      await self.awaitRead(reads, step: step, since: posted, timeout: timeout)
      guard !Task.isCancelled else { return }
      self.restoreIfOpen(transaction)
    }
  }

  /// Polls every `readTick` against wall-clock deadlines: under load a 10 ms sleep can take far
  /// longer, so counting ticks overshot the timeout and cut the settle short. The settle ends
  /// `readTimeout` after the first read at the latest, so a target that keeps reading cannot
  /// hold the rest of the paste.
  @discardableResult
  func awaitRead(_ reads: PasteboardReads, step: Int, since posted: HostTime, timeout: Duration) async -> Bool
  {
    let deadline = environment.now() + timeout
    while reads.read.isEmpty {
      guard !Task.isCancelled else { return false }
      guard environment.now() < deadline else {
        logger.notice("Paste \(step, privacy: .public) unread after \(timeout, privacy: .public)")
        return false
      }
      await sleep(Self.readTick)
    }
    let ms = HostTime.now().milliseconds(since: posted)
    var seen = reads.read.count
    var lastRead = environment.now()
    let settleDeadline = lastRead + Self.readTimeout
    while !Task.isCancelled, environment.now() < settleDeadline {
      if environment.now() - lastRead >= Self.settle(after: reads.read) { break }
      await sleep(Self.readTick)
      if reads.read.count != seen {
        seen = reads.read.count
        lastRead = environment.now()
      }
    }
    logger.notice(
      "Paste \(step, privacy: .public) read after \(ms, format: .fixed(precision: 0), privacy: .public) ms: \(reads.read.joined(separator: ","), privacy: .public)"
    )
    return true
  }

  private static func settle(after read: [String]) -> Duration {
    #if FEATURE_CAPTURE
      if read.allSatisfy({ $0 == PastePlan.fileURL || $0 == PastePlan.filenames }) { return fileReadSettle }
    #endif
    return readSettle
  }

  func restoreIfOpen(_ transaction: ClipboardTransaction) {
    // Each write gets a fresh change count, so it identifies the transaction.
    guard open?.ownedChangeCount == transaction.ownedChangeCount else { return }
    restoreTimer = nil
    flushPendingRestore()
  }
}
