import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// What the voice mark draws from the release to the paste, in a real window. The pill's own time
  /// stands still until a test moves it on, so a busy machine never gets to the long wait by itself.
  @MainActor @Suite(.serialized) struct VoiceWaitTests {
    @MainActor final class Desk {
      let player = PillStageRig.Player(isStopped: true)
      let window: NSWindow
      var drawn: [[Double]] = []

      init(reduceMotion: Bool = false) {
        player.meter.hear(PillStageRig.loudness)
        window = PillStageRig.window(
          PillStageRig.PlayerStage(player: player, stage: .notch).environment(player.meter)
            .environment(\.reduceMotionOverride, reduceMotion),
          appearance: .darkAqua)
        player.meter.onDraw = { [unowned self] in drawn.append($0) }
      }

      /// Records until the pill is at rest and lets go. Returns the recording's last frame.
      func release() async throws -> (bars: [Double], image: NSBitmapImageRep) {
        atRest([PillTests.press, PillTests.recording])
        drawn = []
        try await waitForFrames(11)
        let image = try PillStageRig.capture(window)
        let bars = try #require(drawn.last)
        drawn = []
        player.send(.dictation(.transcribing))
        return (bars, image)
      }

      func atRest(_ events: [PillEvent]) {
        PillStageRig.atRest {
          for event in events { player.send(event) }
          window.contentView?.layoutSubtreeIfNeeded()
        }
      }

      /// A busy machine draws fewer frames a second, so this waits for them instead of a time.
      func waitForFrames(_ count: Int) async throws {
        try await PillStageRig.until("\(count) frames are drawn") { drawn.count >= count }
      }

      /// The wait gets long now.
      func waitForSweep() async throws -> VoiceSweepView {
        player.wait(PillCore.longWaitDelay)
        try await PillStageRig.until("the wave runs") { sweep(in: window) != nil }
        return try #require(sweep(in: window))
      }
    }

    /// How often to look for a change that must not come, about once a frame.
    static let looks = 15

    static func sweep(in window: NSWindow) -> VoiceSweepView? {
      func find(_ view: NSView) -> VoiceSweepView? {
        view as? VoiceSweepView ?? view.subviews.lazy.compactMap(find).first
      }
      return window.contentView.flatMap(find)
    }

    @Test func `from the release to the delay the mark draws nothing and holds its last bars`() async throws {
      let desk = Desk()
      defer { desk.window.close() }
      let last = try await desk.release()
      desk.player.wait(PillCore.longWaitDelay - .milliseconds(1))
      for look in 0..<Self.looks {
        try await Task.sleep(for: .milliseconds(20))
        #expect(desk.drawn.isEmpty)
        #expect(Self.sweep(in: desk.window) == nil)
        if look == 0 || look == Self.looks - 1 {
          #expect(try Self.pixels(PillStageRig.capture(desk.window)) == Self.pixels(last.image))
          desk.drawn = []
        }
      }
      let sweep = try await desk.waitForSweep()
      #expect(sweep.bars.map(\.bounds.height) == last.bars.map(VoiceMark.barHeight))
    }

    /// What the pill can hold when the user lets go. The last is still on its way.
    static let held: [(name: String, events: [PillEvent], isUnderway: Bool)] = [
      ("two captures", [PillTests.shots(2)], false),
      ("an open list", [PillTests.shots(3), .hover(.drop)], false),
      ("a video", film, false),
      ("a video's controls", film + [.hover(.pill)], false),
      ("a video's question", film + [.hover(.pill), .video(.trashPressed)], false),
      ("a drop that just left", [PillTests.shots(1)], true),
    ]
    static let film: [PillEvent] = [.video(.picked), .video(.started(firstFrameAt: .now))]

    @Test(arguments: 0..<6, [false, true])
    func `the whole pill stands still from the release to the paste`(index: Int, reduceMotion: Bool)
      async throws
    {
      let held = Self.held[index]
      // Under Reduce Motion a drop that just came is still fading in, which nothing can end early.
      if reduceMotion, held.isUnderway { return }
      let desk = Desk(reduceMotion: reduceMotion)
      defer { desk.window.close() }
      desk.atRest([PillTests.press, PillTests.recording])
      if held.isUnderway {
        for event in held.events { desk.player.send(event) }
        try await Task.sleep(for: .milliseconds(100))
      } else {
        desk.atRest(held.events)
      }
      let width = desk.player.drawing.width
      desk.player.send(.dictation(.transcribing))
      #expect(desk.player.drawing.width == width)
      let first = Self.pixels(try PillStageRig.capture(desk.window))
      desk.player.send(PillTests.shots(5))
      desk.player.send(.hover(.drop))
      for look in 1...Self.looks {
        try await Task.sleep(for: .milliseconds(20))
        #expect(
          try Self.pixels(PillStageRig.capture(desk.window)) == first, "\(held.name) at look \(look)")
      }
    }

    @Test func `a long wait is animated by the render server until the check has taken over`() async throws {
      let desk = Desk()
      defer { desk.window.close() }
      _ = try await desk.release()
      let sweep = try await desk.waitForSweep()
      let shown = try #require(sweep.bars[4].presentation()).opacity
      try await PillStageRig.until("the wave reaches the middle bar") {
        sweep.bars[4].presentation()?.opacity != shown
      }
      #expect(sweep.bars.allSatisfy { $0.animation(forKey: "sweep")?.repeatCount == .infinity })
      desk.player.send(.dictation(.pasting))
      try await Task.sleep(for: .milliseconds(300))
      #expect(Self.sweep(in: desk.window) === sweep)
      #expect(desk.drawn.isEmpty)
      desk.player.send(.dictation(.complete))
      try await PillStageRig.until("the wave is gone") { Self.sweep(in: desk.window) == nil }
      #expect(desk.drawn.isEmpty)
    }

    @Test func `the wave runs from left to right through every bar`() throws {
      let crests = try VoiceSweepView(held: Array(repeating: 0, count: VoiceMark.count)).bars.map { bar in
        let sweep = try #require(bar.animation(forKey: "sweep") as? CAAnimationGroup)
        let height = try #require(sweep.animations?.first as? CAKeyframeAnimation)
        let heights = try #require(height.values as? [CGFloat])
        return try #require(heights.indices.max { heights[$0] < heights[$1] })
      }
      #expect(crests == crests.sorted())
      #expect(Set(crests).count == VoiceMark.count)
    }

    @Test(arguments: [false, true])
    func `a press during the wait shows the live voice at full opacity at once`(isLong: Bool) async throws {
      let desk = Desk()
      defer { desk.window.close() }
      _ = try await desk.release()
      if isLong { _ = try await desk.waitForSweep() }
      desk.player.send(PillTests.press)
      let image = try PillStageRig.capture(desk.window)
      #expect(Self.sweep(in: desk.window) == nil)
      #expect(PillFitTests.brightestVoice(image) > 0.9)
      try await desk.waitForFrames(6)
    }

    /// A one-key hold is hidden at first, so its first phase on the pill can be the recording.
    @Test(arguments: [DictationPhase.starting(.pushToTalk), .recording(.pushToTalk)])
    func `a dictation that starts during the check shows the voice at full opacity at once`(
      start: DictationPhase
    ) async throws {
      let desk = Desk()
      defer { desk.window.close() }
      _ = try await desk.release()
      desk.player.send(.dictation(.complete))
      try await Task.sleep(for: .milliseconds(500))
      desk.player.send(.dictation(start))
      #expect(PillFitTests.brightestVoice(try PillStageRig.capture(desk.window)) > 0.9)
    }

    @Test func `a release after a long wait and a new press holds its bars again`() async throws {
      let desk = Desk()
      defer { desk.window.close() }
      _ = try await desk.release()
      _ = try await desk.waitForSweep()
      desk.player.send(.dictation(.idle))
      _ = try await desk.release()
      desk.player.wait(PillCore.longWaitDelay - .milliseconds(1))
      for _ in 0..<Self.looks {
        #expect(Self.sweep(in: desk.window) == nil)
        try await Task.sleep(for: .milliseconds(20))
      }
      _ = try await desk.waitForSweep()
    }

    @Test func `under Reduce Motion the bars dim and never move`() async throws {
      let desk = Desk(reduceMotion: true)
      defer { desk.window.close() }
      desk.atRest([PillTests.press, PillTests.recording])
      desk.drawn = []
      desk.player.send(.dictation(.transcribing))
      desk.player.wait(PillCore.longWaitDelay)
      try await Task.sleep(for: .milliseconds(300))
      #expect(Self.sweep(in: desk.window) == nil)
      #expect(desk.drawn.isEmpty)
      let light = PillFitTests.brightestVoice(try PillStageRig.capture(desk.window))
      #expect(light > 0.4 && light < 0.7)
    }

    static func pixels(_ image: NSBitmapImageRep) -> Data? {
      image.bitmapData.map { Data(bytes: $0, count: image.bytesPerRow * image.pixelsHigh) }
    }
  }
}
