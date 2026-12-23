import DictationCore
import Foundation
import OverlayCore
import Testing

@testable import Overlay

struct PillCopyTests {
  static let until = HostTime(ticks: 1)

  @Test(arguments: [
    (PillLead.voice(.starting), "Recording"), (.voice(.connecting), "Connecting"),
    (.voice(.recording), "Recording"), (.voice(.transcribing), "Transcribing"),
    (.voice(.pasting), "Pasting"), (.flash(.pasted), "Pasted"),
    (.notice(.manualPaste(until: until)), "Copied. Paste with ⌘V"),
    (.notice(.failure(.noSpeech)), "No speech detected"),
  ])
  func `every state is read out`(lead: PillLead, label: String) {
    #expect(lead.accessibilityLabel == label)
  }

  @Test(arguments: [
    (Notice.manualPaste(until: until), false),
    (.failure(.manualPasteExpired), false),
    (.failure(.nothingToPaste), true),
    (.failure(.microphonePermissionDenied), true),
    (.failure(.captureError(.deviceLost)), true),
    (.failure(.noSpeech), true),
    (.failure(.pasteNotSupported), true),
  ])
  func `a failure has a warning sign`(notice: Notice, needsAttention: Bool) {
    #expect(notice.alert().needsAttention == needsAttention)
  }

  @Test func `a cancel has no copy`() {
    #expect(DictationFailureReason.aborted.overlayMessage?.description == nil)
    #expect(!DictationFailureReason.shown.contains(.aborted))
  }

  @Test(arguments: [
    (DictationFailureReason.microphonePermissionDenied, "Microphone access needed"),
    (.captureError(.noInputDevice), "No microphone found"),
    (.captureError(.startTimedOut), "Microphone didn't start"),
    (.captureError(.stopTimedOut), "Recording didn't stop"),
    (.captureError(.deviceLost), "Microphone disconnected"),
    (.captureError(.captureFailed), "Couldn't record"),
    (.transcriptionError, "Couldn't transcribe"),
    (.noSpeech, "No speech detected"),
    (.modelNotInstalled, "Download a model in Models"),
    (.pasteNotSupported, "Can't paste here"),
    (.pastePermissionDenied, "Accessibility access needed"),
    (.pasteRuntimeError, "Couldn't paste"),
    (.nothingToPaste, "Nothing to paste yet"),
    (.manualPasteExpired, "Saved to Transcripts"),
  ])
  func `each failure has its copy`(reason: DictationFailureReason, copy: String) {
    #expect(reason.overlayMessage?.description == copy)
    #expect(Notice.failure(reason).alert().message == copy)
    #expect(DictationFailureReason.shown.contains(reason))
  }

  @Test func `manual paste asks for command V with a countdown`() {
    let now = Date(timeIntervalSinceReferenceDate: 1000)
    let alert = Notice.manualPaste(until: Self.until.advanced(by: .seconds(4)))
      .alert(now: now, hostNow: Self.until)
    #expect(alert.message == "Copied. Paste with")
    #expect(alert.keys == ["⌘V"])
    #expect(abs((alert.countdown?.ends ?? now).timeIntervalSince(now) - 4) < 0.001)
    #expect(alert.countdown?.total == .seconds(10))
    #expect(alert.accessibilityLabel == "Copied. Paste with ⌘V")
  }
}

struct OverlayAlertTests {
  @Test func `key caps are spoken after the message`() {
    #expect(OverlayAlert("Couldn't paste").accessibilityLabel == "Couldn't paste")
    #expect(
      OverlayAlert("Copied. Paste with", keys: ["⌘V"]).accessibilityLabel == "Copied. Paste with ⌘V")
  }
}

struct CountdownTests {
  @Test func `the countdown ends when the manual paste window closes`() {
    let hostNow = HostTime.now()
    let now = Date(timeIntervalSinceReferenceDate: 1000)
    let open = Notice.wallClock(hostNow.advanced(by: .seconds(4)), now: now, hostNow: hostNow)
    #expect(abs(open.timeIntervalSince(now) - 4) < 0.001)
    let late = Notice.wallClock(hostNow, now: now, hostNow: hostNow.advanced(by: .seconds(1)))
    #expect(late == now)
  }
}
