public enum DictationEvent: Sendable, Equatable {
  case command(DictationCommand, at: HostTime)
  case captureStarted(SessionID)
  case captureStopped(SessionID, samples: [Float])
  case transcribed(SessionID, Transcript)
  case processed(SessionID, Transcript)
  case pasted(SessionID, target: TargetApp?, at: HostTime)
  /// Auto-paste could not reach a text field; the transcript waits on the clipboard.
  case manualPasteNeeded(SessionID, at: HostTime)
  case manualPasteExpired(SessionID)
  case failed(SessionID, DictationFailureReason)
  case terminalDisplayEnded(SessionID)
  /// `Hold.confirmDelay` passed since a one-key hold started.
  case holdConfirmed(SessionID)
  #if FEATURE_CAPTURE
    /// A screenshot or, with `isVideo`, a video was picked; `pick` numbers picks in order. Its
    /// paste waits for it.
    case screenshotPending(SessionID, pick: UInt64, isVideo: Bool = false)
    /// A pick finished: saved with its capture, or failed with nil.
    case screenCaptured(SessionID, pick: UInt64, ScreenCapture?)
    /// `DictationMachine.captureWait`, or `videoWait` for a video, passed with picks still pending.
    case captureWaitExpired(SessionID)
    /// The user removed a saved capture from the dictation before its paste: it is not pasted
    /// or saved, and its file is deleted.
    case captureRemoved(SessionID, fileName: String)
  #endif
}
