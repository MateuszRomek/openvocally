import DictationCore
import OverlayCore
import Testing

struct RecordedFrame: Equatable, Sendable, CustomTestStringConvertible {
  let display: UInt32
  let isInstant: Bool
  let lead: PillLead?

  var testDescription: String { "\(display) \(isInstant) \(String(describing: lead))" }
}

/// Plays the host: owns the clock and delivers every due tick before the next event.
struct FrameRig {
  private var core = PillCore()
  private var now = HostTime(ticks: 1_000_000_000)
  private(set) var frames: [RecordedFrame] = []

  init() {
    deliver(.displays(withMenuBar: [1, 2]))
  }

  mutating func send(_ event: PillEvent, after delay: Duration = .zero) {
    let target = now.advanced(by: delay)
    while let deadline = core.nextDeadline, deadline <= target {
      now = deadline
      deliver(.tick)
    }
    now = target
    deliver(event)
  }

  private mutating func deliver(_ event: PillEvent) {
    for (display, frame) in core.send(event, at: now).sorted(by: { $0.key < $1.key }) {
      frames.append(
        RecordedFrame(display: display, isInstant: frame.isInstant, lead: frame.scene.lead))
    }
  }
}
