import DictationCore
import Foundation
import OverlayCore

extension PillLead {
  /// What VoiceOver reads. The pill draws most states without words.
  var accessibilityLabel: String {
    switch self {
    case .voice(.starting), .voice(.recording): "Recording"
    case .voice(.connecting): "Connecting"
    case .voice(.transcribing): "Transcribing"
    case .voice(.pasting): "Pasting"
    case .flash(.pasted): "Pasted"
    case .notice(let notice): notice.alert().accessibilityLabel
    #if FEATURE_LEARN_FROM_EDITS
      case .offer(let offer): offer.step == .added ? "Added" : "Add \(offer.word)"
    #endif
    }
  }
}

extension Notice {
  /// `now` and `hostNow` convert the manual paste deadline from the dictation clock.
  func alert(now: Date = .now, hostNow: HostTime = .now()) -> OverlayAlert {
    switch self {
    case .manualPaste(let until):
      OverlayAlert(
        "Copied. Paste with", keys: ["⌘V"],
        countdown: Countdown(
          ends: Self.wallClock(until, now: now, hostNow: hostNow), total: DictationMachine.manualPasteWindow))
    case .failure(let reason):
      OverlayAlert(reason.overlayMessage ?? "", needsAttention: reason != .manualPasteExpired)
    }
  }

  /// A deadline already past ends now.
  static func wallClock(_ until: HostTime, now: Date, hostNow: HostTime) -> Date {
    now.addingTimeInterval(until > hostNow ? until.seconds(since: hostNow) : 0)
  }
}

extension DictationFailureReason {
  /// Every reason with an overlay line.
  static let shown: [DictationFailureReason] = [
    .microphonePermissionDenied, .captureError(.noInputDevice), .captureError(.startTimedOut),
    .captureError(.stopTimedOut), .captureError(.deviceLost), .captureError(.captureFailed),
    .transcriptionError, .noSpeech, .modelNotInstalled, .pastePermissionDenied,
    .pasteRuntimeError, .nothingToPaste, .manualPasteExpired,
  ]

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
    case .pastePermissionDenied: "Accessibility access needed"
    case .pasteRuntimeError: "Couldn't paste"
    case .nothingToPaste: "Nothing to paste yet"
    case .manualPasteExpired: "Saved to Transcripts"
    }
  }
}
