#if FEATURE_CAPTURE
  import DictationCore
  import Foundation
  import OverlayCore
  import Testing

  @testable import Overlay

  @MainActor struct CaptureCycleTests {
    private final class Presses {
      var count = 0
    }

    private func cycle(_ presses: Presses, phase: DictationPhase, enabled: Bool = true) -> CaptureCycle {
      let cycle = CaptureCycle { _ in presses.count += 1 }
      cycle.gate.enabled = enabled
      cycle.gate.phaseDidChange(to: phase)
      return cycle
    }

    @Test func pillClickStepsTheCycleLikeTheKey() {
      let presses = Presses()
      let cycle = cycle(presses, phase: .recording(.toggle))
      let pill = CapturePillPanel(cycle: cycle)
      pill.click()
      cycle.press(at: .now())
      #expect(presses.count == 2)
    }

    @Test(arguments: [DictationPhase.recording(.pushToTalk), .stopping, .idle])
    func pillClickPassesTheKeysGate(phase: DictationPhase) {
      let presses = Presses()
      CapturePillPanel(cycle: cycle(presses, phase: phase)).click()
      #expect(presses.count == 0)
    }

    @Test func pillClickIsDroppedWithTheSwitchOff() {
      let presses = Presses()
      CapturePillPanel(cycle: cycle(presses, phase: .recording(.toggle), enabled: false)).click()
      #expect(presses.count == 0)
    }

    @Test func recordingVideoOutranksScreenshots() {
      let start = Date(timeIntervalSince1970: 0)
      #expect(CaptureTally.empty.shown == nil)
      #expect(CaptureTally(screenshots: 2).shown == .screenshots(count: 2, last: nil))
      #expect(CaptureTally(screenshots: 2, videoStartedAt: start).shown == .recording(since: start))
    }
  }
#endif
