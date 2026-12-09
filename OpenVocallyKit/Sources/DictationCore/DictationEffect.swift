public enum DictationEffect: Sendable, Equatable {
  case startCapture(SessionID, pressedAt: HostTime)
  case stopCapture(SessionID, releasedAt: HostTime)
  case cancelCapture(SessionID)
  case transcribe(SessionID, samples: [Float])
  case process(SessionID, Transcript)
  case paste(SessionID, Transcript)
  case pasteLast(SessionID, Transcript)
  /// Reports `.manualPasteExpired` after the duration unless the session moved on.
  case expireManualPaste(SessionID, after: Duration)
  /// The user pressed ⌘V: confirm the paste and restore the clipboard after it.
  case completeManualPaste(SessionID)
  /// Restores the clipboard now. Every exit from the manual window other than a paste.
  case abandonManualPaste(SessionID)
  case endTerminalDisplay(SessionID, after: Duration)
  case latency(LatencyMark)
  case playCue(SoundCue)
  case save(DictationEntry)
  case keepRecording(SessionID, samples: [Float])
  case discardRecording(SessionID)
  case failRecording(SessionID, DictationFailureReason)
  /// Reports `.holdConfirmed` at `at`, the press plus `Hold.confirmDelay`.
  case confirmHold(SessionID, at: HostTime)
  #if FEATURE_CAPTURE
    /// The dictation ended without a transcript, so nothing will ever own these files.
    case discardCaptures([ScreenCapture])
    /// Reports `.captureWaitExpired` after the duration unless the paste already started.
    case expireCaptureWait(SessionID, after: Duration)
    /// `.paste` for a session with captures: each capture in its own paste, then the text.
    case pasteCaptures(SessionID, Transcript, [ScreenCapture])
    case pasteLastCaptures(SessionID, Transcript, [ScreenCapture])
  #endif
}

public enum LatencyMark: Sendable, Equatable {
  case releaseToPasted(Duration)
}
