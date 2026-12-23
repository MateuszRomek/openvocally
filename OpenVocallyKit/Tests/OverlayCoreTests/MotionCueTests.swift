import OverlayCore
import Testing

struct CueRow: Sendable, CustomTestStringConvertible {
  let from: Footprint
  let to: Footprint
  let cause: Cause
  let cue: MotionCue

  init(_ from: Footprint, _ to: Footprint, _ cause: Cause, _ cue: MotionCue) {
    self.from = from
    self.to = to
    self.cause = cause
    self.cue = cue
  }

  var testDescription: String { "\(from) -> \(to) by \(cause)" }
}

private let table: [CueRow] = [
  CueRow(.hidden, .hidden, .key, .content),
  CueRow(.hidden, .hidden, .pointer, .content),
  CueRow(.hidden, .hidden, .arrival, .content),
  CueRow(.hidden, .hidden, .timer, .content),
  CueRow(.hidden, .pill, .key, .appear),
  CueRow(.hidden, .pill, .pointer, .appear),
  CueRow(.hidden, .pill, .arrival, .appear),
  CueRow(.hidden, .pill, .timer, .appear),
  CueRow(.hidden, .notice, .key, .appear),
  CueRow(.hidden, .notice, .pointer, .appear),
  CueRow(.hidden, .notice, .arrival, .appear),
  CueRow(.hidden, .notice, .timer, .appear),
  CueRow(.pill, .hidden, .key, .keyboard),
  CueRow(.pill, .hidden, .pointer, .shrink),
  CueRow(.pill, .hidden, .arrival, .shrink),
  CueRow(.pill, .hidden, .timer, .shrink),
  CueRow(.pill, .pill, .key, .content),
  CueRow(.pill, .pill, .pointer, .content),
  CueRow(.pill, .pill, .arrival, .content),
  CueRow(.pill, .pill, .timer, .content),
  CueRow(.pill, .notice, .key, .keyboard),
  CueRow(.pill, .notice, .pointer, .grow),
  CueRow(.pill, .notice, .arrival, .grow),
  CueRow(.pill, .notice, .timer, .grow),
  CueRow(.notice, .hidden, .key, .keyboard),
  CueRow(.notice, .hidden, .pointer, .shrink),
  CueRow(.notice, .hidden, .arrival, .shrink),
  CueRow(.notice, .hidden, .timer, .shrink),
  CueRow(.notice, .pill, .key, .keyboard),
  CueRow(.notice, .pill, .pointer, .shrink),
  CueRow(.notice, .pill, .arrival, .shrink),
  CueRow(.notice, .pill, .timer, .shrink),
  CueRow(.notice, .notice, .key, .content),
  CueRow(.notice, .notice, .pointer, .content),
  CueRow(.notice, .notice, .arrival, .content),
  CueRow(.notice, .notice, .timer, .content),
]

struct MotionCueTests {
  @Test func `the table covers every footprint pair and cause`() {
    #expect(table.count == Footprint.allCases.count * Footprint.allCases.count * Cause.allCases.count)
  }

  @Test(arguments: table)
  func `choose picks the pinned cue`(row: CueRow) {
    #expect(MotionCue.choose(from: row.from, to: row.to, cause: row.cause) == row.cue)
  }
}
