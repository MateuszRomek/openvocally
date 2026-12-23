import DictationCore
import Foundation
import OverlayCore

extension OverlayActivity {
  /// nil when dictation shows nothing: idle, and a cancel, whose collapse and cue are the
  /// feedback.
  /// `now` and `hostNow` convert the manual paste deadline from the dictation clock.
  /// `wakingMicrophone` names a start that is still waiting for the mic after
  /// `NotchCore.connectingDelay`; a faster start shows no label of its own, so it never flashes.
  init?(
    dictation phase: DictationPhase, wakingMicrophone: Bool = false, now: Date = .now,
    hostNow: HostTime = .now()
  ) {
    switch phase {
    case .idle:
      return nil
    case .starting:
      self = .status(wakingMicrophone ? "Connecting" : "Recording")
    case .recording:
      self = .status("Recording")
    case .stopping, .transcribing:
      self = .status("Transcribing")
    case .pasting:
      self = .status("Pasting")
    case .complete:
      self = .status("Pasted")
    case .awaitingManualPaste(let until):
      self = .alert(
        OverlayAlert(
          "Copied. Paste with", keys: ["⌘V"],
          countdown: Countdown(
            ends: Self.wallClock(until, now: now, hostNow: hostNow),
            total: DictationMachine.manualPasteWindow)))
    case .failed(let reason):
      guard let message = Self.message(for: reason) else { return nil }
      self = .alert(OverlayAlert(message, needsAttention: reason != .manualPasteExpired))
    }
  }

  /// The overlay line for each failure reason. nil for a cancel, which shows nothing.
  static func message(for reason: DictationFailureReason) -> StaticString? {
    reason.overlayMessage
  }
}

extension OverlayActivity {
  /// A deadline already past ends now.
  static func wallClock(_ until: HostTime, now: Date, hostNow: HostTime) -> Date {
    now.addingTimeInterval(until > hostNow ? until.seconds(since: hostNow) : 0)
  }
}

extension DictationFailureReason {
  /// The overlay line for this failure, nil for a cancel, which shows nothing.
  var overlayMessage: StaticString? {
    switch self {
    case .aborted: nil
    case .microphonePermissionDenied: "Microphone access needed"
    case .captureError(.noInputDevice): "No microphone found"
    case .captureError(.startTimedOut): "Microphone didn't start"
    case .captureError(.stopTimedOut): "Recording didn't stop"
    case .captureError(.deviceLost): "Microphone disconnected"
    case .captureError(.captureFailed): "Couldn't record"
    case .transcriptionError: "Couldn't transcribe"
    case .noSpeech: "No speech detected"
    case .modelNotInstalled: "Download a model in Models"
    case .pasteNotSupported: "Can't paste here"
    case .pastePermissionDenied: "Accessibility access needed"
    case .pasteRuntimeError: "Couldn't paste"
    case .nothingToPaste: "Nothing to paste yet"
    case .manualPasteExpired: "Saved to Transcripts"
    }
  }
}

extension OverlayActivity {
  /// Each lead as the phase that led to it, so there is one copy table. The recording mode changes
  /// nothing that is drawn.
  init?(lead: StripLead, now: Date = .now, hostNow: HostTime = .now()) {
    switch lead {
    case .voice(.starting): self.init(dictation: .starting(.pushToTalk))
    case .voice(.connecting): self.init(dictation: .starting(.pushToTalk), wakingMicrophone: true)
    case .voice(.recording): self.init(dictation: .recording(.pushToTalk))
    case .voice(.transcribing): self.init(dictation: .transcribing)
    case .voice(.pasting): self.init(dictation: .pasting)
    case .flash(.pasted): self.init(dictation: .complete)
    case .notice(.manualPaste(let until)):
      self.init(dictation: .awaitingManualPaste(until: until), now: now, hostNow: hostNow)
    case .notice(.failure(let reason)): self.init(dictation: .failed(reason))
    }
  }
}
