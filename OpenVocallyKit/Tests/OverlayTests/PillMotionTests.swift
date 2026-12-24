import DictationCore
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// The springs and crossfades of the real host's panels, which the other suites skip with
  /// `PillStageRig.atRest`. They only wait, so the displays take their time side by side.
  @MainActor struct PillMotionTests {
    @Test(arguments: [0, 1, 2], [false, true])
    func `what moves comes to rest on the shapes of its scene`(display index: Int, reduceMotion: Bool)
      async throws
    {
      let desk = PillHostTests.Desk(reduceMotion: reduceMotion)
      let display = desk.displays[index]
      desk.point(at: display)
      let steps: [[PillEvent]] = [
        [.dictation(PillHostTests.recording)], [PillTests.shots(3)], [.hover(.drop)], PillTests.filming,
        [PillTests.shots(0)], [.dictation(.idle)],
      ]
      desk.host.show(PillHostTests.press)
      for (number, step) in steps.enumerated() {
        for event in step { desk.host.send(event) }
        let end = try desk.restingShapes(on: display)
        try await PillStageRig.until("step \(number) comes to rest") { desk.host.shapes[display.id] == end }
      }
      #expect(desk.host.shapes[display.id] == PillShapes.none)
    }
  }
}
