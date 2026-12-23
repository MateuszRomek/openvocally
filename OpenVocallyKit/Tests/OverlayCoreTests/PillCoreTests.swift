import DictationCore
import OverlayCore
import Testing

private let one = DisplayID(rawValue: 1)
private let two = DisplayID(rawValue: 2)
private let three = DisplayID(rawValue: 3)
private let manualPasteEnd = HostTime(ticks: 9_000_000_000)

private func pill(_ cue: MotionCue, _ lead: PillLead, on display: UInt32 = 1) -> RecordedFrame {
  RecordedFrame(display: display, footprint: .pill, cue: cue, lead: lead)
}

private func notice(_ cue: MotionCue, _ notice: Notice, on display: UInt32 = 1) -> RecordedFrame {
  RecordedFrame(display: display, footprint: .notice, cue: cue, lead: .notice(notice))
}

private func hidden(_ cue: MotionCue, on display: UInt32 = 1) -> RecordedFrame {
  RecordedFrame(display: display, footprint: .hidden, cue: cue, lead: nil)
}

struct Row: CustomTestStringConvertible, Sendable {
  let name: String
  let events: [(PillEvent, Duration)]
  let expected: [RecordedFrame]

  var testDescription: String { name }
}

private let press: PillEvent = .dictation(.starting(.pushToTalk))
private let recording: PillEvent = .dictation(.recording(.pushToTalk))
private let onOne: PillEvent = .pointer(movedOnto: one)
private let onTwo: PillEvent = .pointer(movedOnto: two)
private let onThree: PillEvent = .pointer(movedOnto: three)

private let failureReasons: [DictationFailureReason] = [
  .microphonePermissionDenied,
  .captureError(.noInputDevice), .captureError(.startTimedOut), .captureError(.stopTimedOut),
  .captureError(.deviceLost), .captureError(.captureFailed),
  .transcriptionError, .noSpeech, .modelNotInstalled, .pasteNotSupported,
  .pastePermissionDenied, .pasteRuntimeError, .nothingToPaste, .manualPasteExpired,
]

private let failureRows: [Row] = failureReasons.map { reason in
  Row(
    name: "failure \(reason)",
    events: [
      (onOne, .zero), (recording, .zero), (.dictation(.failed(reason)), .milliseconds(100)),
      (.dictation(.idle), .seconds(2)),
    ],
    expected: [
      pill(.appear, .voice(.recording)), notice(.grow, .failure(reason)), hidden(.shrink),
    ])
}

private let rows: [Row] =
  [
    Row(
      name: "dictation only",
      events: [
        (onOne, .zero), (press, .zero), (recording, .milliseconds(50)),
        (.dictation(.stopping), .seconds(1)), (.dictation(.transcribing), .milliseconds(10)),
        (.dictation(.pasting), .milliseconds(100)), (.dictation(.complete), .milliseconds(20)),
        (.dictation(.idle), .seconds(1)),
      ],
      expected: [
        pill(.appear, .voice(.starting)), pill(.content, .voice(.recording)),
        pill(.content, .voice(.transcribing)), pill(.content, .voice(.pasting)),
        pill(.content, .flash(.pasted)), hidden(.shrink),
      ]),
    Row(
      name: "slow mic",
      events: [(onOne, .zero), (press, .zero), (recording, .milliseconds(450))],
      expected: [
        pill(.appear, .voice(.starting)), pill(.content, .voice(.connecting)),
        pill(.content, .voice(.recording)),
      ]),
    Row(
      name: "fast mic",
      events: [(onOne, .zero), (press, .zero), (recording, .milliseconds(120))],
      expected: [pill(.appear, .voice(.starting)), pill(.content, .voice(.recording))]),
    Row(
      name: "a repeated start keeps the original deadline",
      events: [(onOne, .zero), (press, .zero), (press, .milliseconds(200)), (.tick, .milliseconds(100))],
      expected: [pill(.appear, .voice(.starting)), pill(.content, .voice(.connecting))]),
    Row(
      name: "cancel",
      events: [(onOne, .zero), (recording, .zero), (.dictation(.failed(.aborted)), .seconds(1))],
      expected: [pill(.appear, .voice(.recording)), hidden(.keyboard)]),
    Row(
      name: "manual paste",
      events: [
        (onOne, .zero), (.dictation(.transcribing), .zero),
        (.dictation(.awaitingManualPaste(until: manualPasteEnd)), .milliseconds(100)),
        (.dictation(.complete), .seconds(1)), (.dictation(.idle), .seconds(1)),
      ],
      expected: [
        pill(.appear, .voice(.transcribing)), notice(.grow, .manualPaste(until: manualPasteEnd)),
        pill(.shrink, .flash(.pasted)), hidden(.shrink),
      ]),
    Row(
      name: "press during a notice",
      events: [
        (onOne, .zero), (.dictation(.failed(.noSpeech)), .zero), (press, .seconds(1)),
      ],
      expected: [notice(.appear, .failure(.noSpeech)), pill(.keyboard, .voice(.starting))]),
    Row(
      name: "display hand-off",
      events: [(onOne, .zero), (recording, .zero), (.pointer(movedOnto: two), .seconds(1))],
      expected: [
        pill(.appear, .voice(.recording)), hidden(.shrink, on: 1),
        pill(.appear, .voice(.recording), on: 2),
      ]),
    Row(
      name: "pointer moves while hidden",
      events: [(onOne, .zero), (.pointer(movedOnto: two), .seconds(1)), (onOne, .seconds(1))],
      expected: []),
    Row(
      name: "ticks with nothing due change nothing",
      events: [(onOne, .zero), (recording, .zero), (.tick, .seconds(1)), (.tick, .zero)],
      expected: [pill(.appear, .voice(.recording))]),
    Row(
      name: "pointer onto a display without a menu bar while recording",
      events: [(onOne, .zero), (recording, .zero), (onThree, .seconds(1))],
      expected: [pill(.appear, .voice(.recording)), hidden(.shrink, on: 1)]),
    Row(
      name: "press on a display without a menu bar shows once the pointer reaches one",
      events: [(onThree, .zero), (recording, .zero), (onTwo, .seconds(1))],
      expected: [pill(.appear, .voice(.recording), on: 2)]),
    Row(
      name: "the active display is unplugged mid-recording",
      events: [
        (onOne, .zero), (recording, .zero), (.displays(withMenuBar: [two]), .seconds(1)),
        (onTwo, .milliseconds(150)),
      ],
      expected: [
        pill(.appear, .voice(.recording)), hidden(.shrink, on: 1),
        pill(.appear, .voice(.recording), on: 2),
      ]),
    Row(
      name: "a display gains a menu bar under the pointer while recording",
      events: [
        (.displays(withMenuBar: [one]), .zero), (onTwo, .zero), (recording, .zero),
        (.displays(withMenuBar: [one, two]), .seconds(1)),
      ],
      expected: [pill(.appear, .voice(.recording), on: 2)]),
    Row(
      name: "notice hand-off between displays with a menu bar",
      events: [(onOne, .zero), (.dictation(.failed(.noSpeech)), .zero), (onTwo, .seconds(1))],
      expected: [
        notice(.appear, .failure(.noSpeech)), hidden(.shrink, on: 1),
        notice(.appear, .failure(.noSpeech), on: 2),
      ]),
  ] + failureRows

struct PillCoreTests {
  @Test(arguments: rows)
  func `events produce exactly the expected frames`(row: Row) {
    var rig = CueRig()
    for (event, delay) in row.events {
      rig.send(event, after: delay)
    }
    #expect(rig.frames == row.expected)
  }

  @Test func `nothing shows before the pointer reports a display`() {
    var core = PillCore()
    let outcome = core.send(.dictation(.recording(.toggle)), at: HostTime(ticks: 1))
    #expect(outcome.frames.isEmpty)
    #expect(core.scene.lead == .voice(.recording))
  }

  @Test func `nothing shows before the displays with a menu bar are known`() {
    var core = PillCore()
    _ = core.send(.pointer(movedOnto: one), at: HostTime(ticks: 1))
    let outcome = core.send(.dictation(.recording(.toggle)), at: HostTime(ticks: 2))
    #expect(outcome.frames.isEmpty)
    #expect(core.activeDisplay == nil)
  }
}
