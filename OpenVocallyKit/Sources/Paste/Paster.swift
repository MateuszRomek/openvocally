import AppKit
import ApplicationServices
import DictationCore
import os

private let latencySignposter = OSSignposter(subsystem: "com.openvocally.app", category: "latency")

public enum PasteFailure: Error, Sendable, Equatable {
  case accessibilityNotGranted
  /// Both attempts failed to build the Cmd+V events.
  case keystrokeFailed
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
  static let manualRestoreDelay: Duration = .milliseconds(900)

  private let focusedField: @Sendable () -> FocusedField
  /// Open from our first write until its restore, so a quit mid-paste still restores.
  private var open: ClipboardTransaction?
  /// Set while `open` waits for the user's ⌘V.
  private var awaitingManualPaste = false
  private var restoreTimer: Task<Void, Never>?

  public init() {
    self.init(
      pasteboard: SystemPasteboard(),
      keystroke: CGPasteKeystroke(),
      isTrusted: { AXIsProcessTrusted() },
      frontmostApp: {
        NSWorkspace.shared.frontmostApplication.map {
          TargetApp(name: $0.localizedName, bundleIdentifier: $0.bundleIdentifier)
        }
      },
      focusedField: { FocusedField(FocusProbe.read()) },
      sleep: { try? await Task.sleep(for: $0) }
    )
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
    for attempt in 1...2 {
      if attempt == 2 {
        await sleep(Self.retryDelay)
        keyStart = HostTime.now()
        guard var transaction = open else { return .failed(.keystrokeFailed) }
        guard transaction.rewrite(on: pasteboard) else {
          open = nil
          return .failed(.keystrokeFailed)
        }
        open = transaction
      }
      if let at = await keystroke.postCommandV() {
        if kind == .dictation {
          let ms = at.milliseconds(since: keyStart)
          latencySignposter.emitEvent(
            "LB-02-keyPost", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
        }
        scheduleRestore(after: kind.restoreDelay)
        return .pasted(target: target, at: at)
      }
      logger.error("Cmd+V attempt \(attempt, privacy: .public) failed")
    }
    if kind == .dictation, open != nil {
      awaitingManualPaste = true
      return .needsManualPaste
    }
    flushPendingRestore()
    return .failed(.keystrokeFailed)
  }

  #if FEATURE_CAPTURE
    /// Without a read the next paste goes ahead after this long, so an app that takes no image
    /// costs at most this per capture.
    static let readTimeout: Duration = .milliseconds(1500)
    static let readTick: Duration = .milliseconds(10)
    /// After the first read, how long the target may go without reading another type before the
    /// paste counts as consumed. Apps read several types of one item.
    static let readSettle: Duration = .milliseconds(100)

    /// Pastes every capture in its own paste, then the text. Each item stays on the clipboard
    /// until the target read it, and the clipboard is restored once the text was read. With no
    /// text field focused only the text goes through the manual paste window.
    public func paste(_ attachments: [PasteAttachment], then transcript: Transcript) async -> PasteOutcome {
      guard !attachments.isEmpty else { return await paste(transcript) }
      guard isTrusted() else { return .failed(.accessibilityNotGranted) }
      if focusedField() == .noTextField { return await paste(transcript) }
      flushPendingRestore()
      let target = frontmostApp()
      let items = PastePlan.items(
        attachments, then: transcript.text, for: PasteTarget(bundleIdentifier: target?.bundleIdentifier))
      let saved = pasteboard.readItems()
      for (index, item) in items.enumerated() {
        let reads = PasteboardReads()
        guard let at = await post(item, reads: reads, saved: saved), let transaction = open else {
          flushPendingRestore()
          return .failed(.keystrokeFailed)
        }
        if index == items.count - 1 {
          restoreTimer = Task {
            await self.awaitRead(reads, step: index, since: at)
            guard !Task.isCancelled else { return }
            self.restoreIfOpen(transaction)
          }
          return .pasted(target: target, at: at)
        }
        await awaitRead(reads, step: index, since: at)
        guard transaction.isCurrent(on: pasteboard) else {
          logger.notice("Clipboard changed during the capture paste; the rest is dropped")
          open = nil
          return .failed(.keystrokeFailed)
        }
      }
      return .failed(.keystrokeFailed)
    }

    private func post(_ item: PasteboardItemSnapshot, reads: PasteboardReads, saved: [PasteboardItemSnapshot])
      async -> HostTime?
    {
      for attempt in 1...2 {
        if attempt == 2 {
          await sleep(Self.retryDelay)
          if let open, !open.isCurrent(on: pasteboard) { return nil }
        }
        open = ClipboardTransaction.written(
          saved: saved, ownedChangeCount: pasteboard.replaceObserved(with: item, reads: reads))
        if let at = await keystroke.postCommandV() { return at }
        logger.error("Cmd+V attempt \(attempt, privacy: .public) failed")
      }
      return nil
    }

    private func awaitRead(_ reads: PasteboardReads, step: Int, since posted: HostTime) async {
      var waited = Duration.zero
      while reads.read.isEmpty {
        guard waited < Self.readTimeout else {
          logger.notice("Paste \(step, privacy: .public) unread after \(Self.readTimeout, privacy: .public)")
          return
        }
        await sleep(Self.readTick)
        waited += Self.readTick
      }
      let ms = HostTime.now().milliseconds(since: posted)
      var seen = 0
      repeat {
        seen = reads.read.count
        await sleep(Self.readSettle)
      } while reads.read.count != seen
      logger.notice(
        "Paste \(step, privacy: .public) read after \(ms, format: .fixed(precision: 0), privacy: .public) ms: \(reads.read.joined(separator: ","), privacy: .public)"
      )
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
