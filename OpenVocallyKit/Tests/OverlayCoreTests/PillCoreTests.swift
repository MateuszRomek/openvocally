import DictationCore
import OverlayCore
import Testing

private let one = DisplayID(rawValue: 1)
private let two = DisplayID(rawValue: 2)
private let three = DisplayID(rawValue: 3)
private let manualPasteEnd = HostTime(ticks: 9_000_000_000)

private enum Swap { case atOnce, animated }

private func shown(_ swap: Swap, _ lead: PillLead, on display: UInt32 = 1) -> RecordedFrame {
  RecordedFrame(display: display, isInstant: swap == .atOnce, lead: lead)
}

private func notice(_ swap: Swap, _ notice: Notice, on display: UInt32 = 1) -> RecordedFrame {
  shown(swap, .notice(notice), on: display)
}

private func hidden(_ swap: Swap, on display: UInt32 = 1) -> RecordedFrame {
  RecordedFrame(display: display, isInstant: swap == .atOnce, lead: nil)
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
      shown(.atOnce, .voice(.recording)), notice(.animated, .failure(reason)), hidden(.animated),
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
        shown(.atOnce, .voice(.starting)), shown(.animated, .voice(.recording)),
        shown(.animated, .voice(.transcribing)), shown(.animated, .voice(.pasting)),
        shown(.animated, .flash(.pasted)), hidden(.animated),
      ]),
    Row(
      name: "slow mic",
      events: [(onOne, .zero), (press, .zero), (recording, .milliseconds(450))],
      expected: [
        shown(.atOnce, .voice(.starting)), shown(.animated, .voice(.connecting)),
        shown(.animated, .voice(.recording)),
      ]),
    Row(
      name: "fast mic",
      events: [(onOne, .zero), (press, .zero), (recording, .milliseconds(120))],
      expected: [shown(.atOnce, .voice(.starting)), shown(.animated, .voice(.recording))]),
    Row(
      name: "a repeated start keeps the original deadline",
      events: [(onOne, .zero), (press, .zero), (press, .milliseconds(200)), (.tick, .milliseconds(100))],
      expected: [shown(.atOnce, .voice(.starting)), shown(.animated, .voice(.connecting))]),
    Row(
      name: "cancel",
      events: [(onOne, .zero), (recording, .zero), (.dictation(.failed(.aborted)), .seconds(1))],
      expected: [shown(.atOnce, .voice(.recording)), hidden(.atOnce)]),
    Row(
      name: "manual paste",
      events: [
        (onOne, .zero), (.dictation(.transcribing), .zero),
        (.dictation(.awaitingManualPaste(until: manualPasteEnd)), .milliseconds(100)),
        (.dictation(.complete), .seconds(1)), (.dictation(.idle), .seconds(1)),
      ],
      expected: [
        shown(.atOnce, .voice(.transcribing)), notice(.animated, .manualPaste(until: manualPasteEnd)),
        shown(.animated, .flash(.pasted)), hidden(.animated),
      ]),
    Row(
      name: "press during a notice",
      events: [
        (onOne, .zero), (.dictation(.failed(.noSpeech)), .zero), (press, .seconds(1)),
      ],
      expected: [notice(.atOnce, .failure(.noSpeech)), shown(.atOnce, .voice(.starting))]),
    Row(
      name: "a press during the check, then a capture before the microphone records",
      events: [
        (onOne, .zero), (.dictation(.complete), .zero), (press, .milliseconds(100)),
        (.captures([CaptureItem(fileName: "a")]), .milliseconds(50)), (recording, .milliseconds(50)),
      ],
      expected: [
        shown(.atOnce, .flash(.pasted)), shown(.atOnce, .voice(.starting)),
        shown(.atOnce, .voice(.starting)), shown(.animated, .voice(.recording)),
      ]),
    Row(
      name: "a one-key hold confirmed during the check",
      events: [(onOne, .zero), (.dictation(.complete), .zero), (recording, .milliseconds(100))],
      expected: [shown(.atOnce, .flash(.pasted)), shown(.atOnce, .voice(.recording))]),
    Row(
      name: "display hand-off",
      events: [(onOne, .zero), (recording, .zero), (.pointer(movedOnto: two), .seconds(1))],
      expected: [
        shown(.atOnce, .voice(.recording)), hidden(.animated, on: 1),
        shown(.atOnce, .voice(.recording), on: 2),
      ]),
    Row(
      name: "pointer moves while hidden",
      events: [(onOne, .zero), (.pointer(movedOnto: two), .seconds(1)), (onOne, .seconds(1))],
      expected: []),
    Row(
      name: "ticks with nothing due change nothing",
      events: [(onOne, .zero), (recording, .zero), (.tick, .seconds(1)), (.tick, .zero)],
      expected: [shown(.atOnce, .voice(.recording))]),
    Row(
      name: "pointer onto a display without a menu bar while recording",
      events: [(onOne, .zero), (recording, .zero), (onThree, .seconds(1))],
      expected: [shown(.atOnce, .voice(.recording)), hidden(.animated, on: 1)]),
    Row(
      name: "press on a display without a menu bar shows once the pointer reaches one",
      events: [(onThree, .zero), (recording, .zero), (onTwo, .seconds(1))],
      expected: [shown(.atOnce, .voice(.recording), on: 2)]),
    Row(
      name: "the active display is unplugged mid-recording",
      events: [
        (onOne, .zero), (recording, .zero), (.displays(withMenuBar: [two]), .seconds(1)),
        (onTwo, .milliseconds(150)),
      ],
      expected: [
        shown(.atOnce, .voice(.recording)), hidden(.animated, on: 1),
        shown(.atOnce, .voice(.recording), on: 2),
      ]),
    Row(
      name: "a display gains a menu bar under the pointer while recording",
      events: [
        (.displays(withMenuBar: [one]), .zero), (onTwo, .zero), (recording, .zero),
        (.displays(withMenuBar: [one, two]), .seconds(1)),
      ],
      expected: [shown(.atOnce, .voice(.recording), on: 2)]),
    Row(
      name: "notice hand-off between displays with a menu bar",
      events: [(onOne, .zero), (.dictation(.failed(.noSpeech)), .zero), (onTwo, .seconds(1))],
      expected: [
        notice(.atOnce, .failure(.noSpeech)), hidden(.animated, on: 1),
        notice(.atOnce, .failure(.noSpeech), on: 2),
      ]),
  ] + failureRows

struct PillCoreTests {
  @Test(arguments: rows)
  func `events produce exactly the expected frames`(row: Row) {
    var rig = FrameRig()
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
