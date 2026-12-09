#if FEATURE_CAPTURE
  import DictationCore
  import Foundation
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "paste")

  extension Paster {
    /// The settle after a read of the file URL alone. The target then loads the file and inserts
    /// it after the read: Safari read a screenshot's URL 85 ms after its Cmd+V, then dropped it
    /// when the next Cmd+V came 150 ms later.
    static let fileReadSettle: Duration = .milliseconds(400)
    /// After an unread capture, how long the rest waits for the queued Cmd+V before its own, and
    /// then stays on the clipboard: Safari ran queued Cmd+Vs into a plain textarea over 3 s
    /// late, and a late one must not paste the restored clipboard.
    static let lateReadTimeout: Duration = .seconds(3)

    /// One capture paste: what was on the clipboard before, where it goes, and in what order.
    struct CaptureRun {
      let plan: PastePlan
      let saved: [PasteboardItemSnapshot]
      let target: TargetApp?
      let process: pid_t?
    }

    enum StepResult {
      case read
      case unread(at: HostTime)
      case stop(PasteOutcome)
    }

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
      let run = CaptureRun(
        plan: PastePlan(
          attachments, then: transcript.text, for: PasteTarget(bundleIdentifier: target?.bundleIdentifier)),
        saved: pasteboard.readItems(), target: target, process: environment.frontmostProcess())
      guard environment.frontmostProcess() == run.process else {
        logger.notice("Frontmost app changed before the first paste; the rest is dropped")
        flushPendingRestore()
        return .failed(.targetChanged)
      }
      let text = run.plan.indices.upperBound - 1
      for step in run.plan.indices.dropLast() {
        guard let item = run.plan.item(at: step) else { continue }
        switch await postAndAwait(item, step: step, run) {
        case .read: continue
        case .unread(let at): return await finishWithRemainder(from: step, after: at, run)
        case .stop(let outcome): return outcome
        }
      }
      guard let item = run.plan.item(at: text) else { return .failed(.keystrokeFailed) }
      let reads = PasteboardReads()
      write(item, reads: reads, run)
      return await postLast(item, reads: reads, step: text, timeout: Self.readTimeout, run)
    }

    /// Pastes one capture and waits for the target to read it.
    private func postAndAwait(_ item: PasteboardItemSnapshot, step: Int, _ run: CaptureRun) async
      -> StepResult
    {
      let reads = PasteboardReads()
      write(item, reads: reads, run)
      guard let at = await post(item, reads: reads, run), let transaction = open else {
        return .stop(postFailed())
      }
      let read = await awaitRead(reads, step: step, since: at, timeout: Self.readTimeout)
      if let outcome = stillOurs(transaction, run, at: at, during: "the capture paste") {
        return .stop(outcome)
      }
      guard read else {
        logger.notice("Paste \(step, privacy: .public) unread; the rest goes as paths and text")
        return .unread(at: at)
      }
      return .read
    }

    /// After an unread capture everything left goes as one paste of paths and text. The unread
    /// paste's Cmd+V may still be queued in the target: Safari ran it in a plain textarea seconds
    /// late. That Cmd+V takes the rest when it comes, so no second one duplicates it.
    private func finishWithRemainder(from unread: Int, after at: HostTime, _ run: CaptureRun) async
      -> PasteOutcome
    {
      let step = run.plan.indices.upperBound - 1
      let item = run.plan.remainder(from: unread)
      let reads = PasteboardReads()
      write(item, reads: reads, run)
      if let transaction = open {
        if await awaitRead(reads, step: step, since: at, timeout: Self.lateReadTimeout) {
          restoreIfOpen(transaction)
          return .pasted(target: run.target, at: at)
        }
        if let outcome = stillOurs(transaction, run, at: at, during: "the late wait") { return outcome }
      }
      return await postLast(item, reads: reads, step: step, timeout: Self.lateReadTimeout, run)
    }

    /// The final paste: the clipboard is restored once the target read it or after `timeout`.
    private func postLast(
      _ item: PasteboardItemSnapshot, reads: PasteboardReads, step: Int, timeout: Duration, _ run: CaptureRun
    ) async -> PasteOutcome {
      guard let at = await post(item, reads: reads, run), let transaction = open else { return postFailed() }
      scheduleRestoreAfterRead(transaction, reads: reads, step: step, since: at, timeout: timeout)
      return .pasted(target: run.target, at: at)
    }

    private func write(_ item: PasteboardItemSnapshot, reads: PasteboardReads, _ run: CaptureRun) {
      open = .observed(
        saved: run.saved, ownedChangeCount: pasteboard.replaceObserved(with: item, reads: reads), reads: reads
      )
    }

    /// Cmd+V for the item already on the clipboard; the retry writes it again unless someone copied.
    private func post(_ item: PasteboardItemSnapshot, reads: PasteboardReads, _ run: CaptureRun) async
      -> HostTime?
    {
      await postCommandV {
        guard self.open?.isCurrent(on: self.pasteboard) == true else {
          self.open = nil
          return false
        }
        self.write(item, reads: reads, run)
        return true
      }
    }

    private func postFailed() -> PasteOutcome {
      if open == nil {
        logger.notice("Clipboard changed before a capture paste retry; the rest is dropped")
        return .failed(.clipboardChanged)
      }
      flushPendingRestore()
      return .failed(.keystrokeFailed)
    }

    /// nil while the paste may go on. Someone copying keeps their copy; a cancel keeps what was
    /// pasted; another app in front drops the rest.
    private func stillOurs(
      _ transaction: ClipboardTransaction, _ run: CaptureRun, at: HostTime, during phase: StaticString
    ) -> PasteOutcome? {
      guard transaction.isCurrent(on: pasteboard) else {
        logger.notice(
          "Clipboard changed during \(String(describing: phase), privacy: .public); the rest is dropped")
        open = nil
        return .failed(.clipboardChanged)
      }
      if Task.isCancelled {
        flushPendingRestore()
        return .pasted(target: run.target, at: at)
      }
      guard environment.frontmostProcess() == run.process else {
        logger.notice(
          "Frontmost app changed during \(String(describing: phase), privacy: .public); the rest is dropped")
        flushPendingRestore()
        return .failed(.targetChanged)
      }
      return nil
    }
  }
#endif
