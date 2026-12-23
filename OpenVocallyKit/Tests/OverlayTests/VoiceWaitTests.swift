import AppKit
import SwiftUI
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// What the voice mark draws from the release to the paste, in a real window.
  @MainActor struct VoiceWaitTests {
    @MainActor final class Desk {
      let player = PillShots.Player()
      let window: NSWindow
      var drawn: [[Double]] = []
      private var released = ContinuousClock.now

      init(reduceMotion: Bool = false) {
        player.meter.hear(PillShots.loudness)
        window = PillShots.window(
          PillShots.PlayerStage(player: player, stage: .notch).environment(player.meter)
            .environment(\.reduceMotionOverride, reduceMotion),
          appearance: .darkAqua)
        player.meter.onDraw = { [unowned self] in drawn.append($0) }
      }

      /// Records until the pill is at rest and lets go. Returns the recording's last frame.
      func release() async throws -> (bars: [Double], image: NSBitmapImageRep) {
        for event in [PillTests.press, PillTests.recording] { player.send(event) }
        try await Task.sleep(for: .milliseconds(700))
        #expect(drawn.count > 10)
        let image = try PillShots.capture(window)
        let bars = try #require(drawn.last)
        drawn = []
        released = .now
        player.send(.dictation(.transcribing))
        return (bars, image)
      }

      var sinceRelease: Duration { .now - released }

      func waitForSweep() async throws -> VoiceSweepView {
        for _ in 0..<200 {
          if let sweep = sweep(in: window) { return sweep }
          try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(sweep(in: window))
      }
    }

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
      var looks = 0
      while true {
        try await Task.sleep(for: .milliseconds(10))
        let (drawn, sweep) = (desk.drawn, Self.sweep(in: desk.window))
        let image = looks == 0 ? try PillShots.capture(desk.window) : nil
        guard desk.sinceRelease < OverlayMetrics.pillWorkDelay else { break }
        #expect(drawn.isEmpty)
        #expect(sweep == nil)
        if let image { #expect(Self.pixels(image) == Self.pixels(last.image)) }
        looks += 1
      }
      #expect(looks > 3)
      let sweep = try await desk.waitForSweep()
      #expect(sweep.bars.map(\.bounds.height) == last.bars.map(VoiceMark.barHeight))
    }

    @Test func `a long wait is animated by the render server until the check has taken over`() async throws {
      let desk = Desk()
      defer { desk.window.close() }
      _ = try await desk.release()
      let sweep = try await desk.waitForSweep()
      #expect(desk.sinceRelease >= OverlayMetrics.pillWorkDelay)
      let shown = try #require(sweep.bars[4].presentation()).opacity
      try await Task.sleep(for: .milliseconds(200))
      #expect(sweep.bars[4].presentation()?.opacity != shown)
      #expect(sweep.bars.allSatisfy { $0.animation(forKey: "sweep")?.repeatCount == .infinity })
      desk.player.send(.dictation(.pasting))
      try await Task.sleep(for: .milliseconds(300))
      #expect(Self.sweep(in: desk.window) === sweep)
      #expect(desk.drawn.isEmpty)
      desk.player.send(.dictation(.complete))
      for _ in 0..<200 where Self.sweep(in: desk.window) != nil {
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(Self.sweep(in: desk.window) == nil)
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

    @Test func `a mark that is fading out when its delay ends never starts the sweep`() async throws {
      let desk = Desk()
      defer { desk.window.close() }
      _ = try await desk.release()
      try await Task.sleep(for: OverlayMetrics.pillWorkDelay - .milliseconds(100))
      guard desk.sinceRelease < OverlayMetrics.pillWorkDelay else { return }
      desk.player.send(.dictation(.complete))
      while desk.sinceRelease < OverlayMetrics.pillWorkDelay + .milliseconds(400) {
        #expect(Self.sweep(in: desk.window) == nil)
        try await Task.sleep(for: .milliseconds(10))
      }
      desk.player.send(.dictation(.idle))
      try await Task.sleep(for: .milliseconds(400))
      #expect(desk.drawn.isEmpty)
    }

    @Test(arguments: [false, true])
    func `a press during the wait shows the live voice at full opacity at once`(isLong: Bool) async throws {
      let desk = Desk()
      defer { desk.window.close() }
      _ = try await desk.release()
      if isLong { _ = try await desk.waitForSweep() }
      desk.player.send(PillTests.press)
      let image = try PillShots.capture(desk.window)
      #expect(Self.sweep(in: desk.window) == nil)
      #expect(PillFitTests.brightestVoice(image) > 0.9)
      try await Task.sleep(for: .milliseconds(300))
      #expect(desk.drawn.count > 5)
    }

    @Test func `under Reduce Motion the bars dim and never move`() async throws {
      let desk = Desk(reduceMotion: true)
      defer { desk.window.close() }
      for event in [PillTests.press, PillTests.recording] { desk.player.send(event) }
      try await Task.sleep(for: .milliseconds(300))
      desk.drawn = []
      desk.player.send(.dictation(.transcribing))
      try await Task.sleep(for: OverlayMetrics.pillWorkDelay + .milliseconds(200))
      #expect(Self.sweep(in: desk.window) == nil)
      #expect(desk.drawn.isEmpty)
      let light = PillFitTests.brightestVoice(try PillShots.capture(desk.window))
      #expect(light > 0.4 && light < 0.7)
    }

    static func pixels(_ image: NSBitmapImageRep) -> Data? {
      image.bitmapData.map { Data(bytes: $0, count: image.bytesPerRow * image.pixelsHigh) }
    }
  }
}
