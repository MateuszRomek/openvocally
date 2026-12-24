import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// What the voice mark draws from the release to the paste, in a real window.
  @MainActor struct VoiceWaitTests {
    @MainActor final class Desk {
      let player = PillStageRig.Player()
      let window: NSWindow
      var drawn: [[Double]] = []
      private var released = ContinuousClock.now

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
        for event in [PillTests.press, PillTests.recording] { player.send(event) }
        try await Task.sleep(for: .milliseconds(700))
        try await waitForFrames(11)
        let image = try PillStageRig.capture(window)
        let bars = try #require(drawn.last)
        drawn = []
        released = .now
        player.send(.dictation(.transcribing))
        return (bars, image)
      }

      var sinceRelease: Duration { .now - released }

      /// A busy machine draws fewer frames a second, so this waits for them instead of a time.
      func waitForFrames(_ count: Int) async throws {
        for _ in 0..<500 where drawn.count < count { try await Task.sleep(for: .milliseconds(10)) }
        #expect(drawn.count >= count)
      }

      func waitForSweep() async throws -> VoiceSweepView {
        for _ in 0..<200 {
          if let sweep = sweep(in: window) { return sweep }
          try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(sweep(in: window))
      }
    }

    /// The time from the release to the paste is short, and a busy machine can spend all of it on one
    /// frame. An attempt that saw too little of it proves nothing, so another one follows.
    static func untilSeen(_ enough: Int, _ attempt: () async throws -> Int) async throws {
      for _ in 0..<10 where try await attempt() >= enough { return }
      Issue.record("never looked \(enough) times before the delay ended")
    }

    static func sweep(in window: NSWindow) -> VoiceSweepView? {
      func find(_ view: NSView) -> VoiceSweepView? {
        view as? VoiceSweepView ?? view.subviews.lazy.compactMap(find).first
      }
      return window.contentView.flatMap(find)
    }

    @Test func `from the release to the delay the mark draws nothing and holds its last bars`() async throws {
      try await Self.untilSeen(2) {
        let desk = Desk()
        defer { desk.window.close() }
        let last = try await desk.release()
        var looks = 0
        while true {
          try await Task.sleep(for: .milliseconds(10))
          let (drawn, sweep) = (desk.drawn, Self.sweep(in: desk.window))
          let image = looks == 0 ? try PillStageRig.capture(desk.window) : nil
          guard desk.sinceRelease < OverlayMetrics.pillWorkDelay else { break }
          #expect(drawn.isEmpty)
          #expect(sweep == nil)
          if let image { #expect(Self.pixels(image) == Self.pixels(last.image)) }
          looks += 1
        }
        let sweep = try await desk.waitForSweep()
        #expect(sweep.bars.map(\.bounds.height) == last.bars.map(VoiceMark.barHeight))
        return looks
      }
    }

    /// What the pill can hold when the user lets go. The last is still on its way.
    static let held: [(name: String, events: [PillEvent], rest: Duration)] = [
      ("two captures", [PillTests.shots(2)], .milliseconds(900)),
      ("an open list", [PillTests.shots(3), .hover(.drop)], .milliseconds(900)),
      ("a video", film, .milliseconds(900)),
      ("a video's controls", film + [.hover(.pill)], .milliseconds(900)),
      ("a video's question", film + [.hover(.pill), .video(.trashPressed)], .milliseconds(900)),
      ("a drop that just left", [PillTests.shots(1)], .milliseconds(100)),
    ]
    static let film: [PillEvent] = [.video(.picked), .video(.started(firstFrameAt: .now))]

    @Test(arguments: 0..<6, [false, true])
    func `the whole pill stands still from the release to the paste`(index: Int, reduceMotion: Bool)
      async throws
    {
      // Under Reduce Motion a drop that just came is still fading in, which nothing can end early.
      if reduceMotion, index == Self.held.count - 1 { return }
      try await Self.untilSeen(1) {
        let desk = Desk(reduceMotion: reduceMotion)
        defer { desk.window.close() }
        for event in [PillTests.press, PillTests.recording] { desk.player.send(event) }
        try await Task.sleep(for: .milliseconds(700))
        for event in Self.held[index].events { desk.player.send(event) }
        try await Task.sleep(for: Self.held[index].rest)
        let width = desk.player.drawing.width
        let release = ContinuousClock.now
        desk.player.send(.dictation(.transcribing))
        #expect(desk.player.drawing.width == width)
        let first = Self.pixels(try PillStageRig.capture(desk.window))
        desk.player.send(PillTests.shots(5))
        desk.player.send(.hover(.drop))
        var looks = 0
        while true {
          try await Task.sleep(for: .milliseconds(20))
          let next = Self.pixels(try PillStageRig.capture(desk.window))
          guard .now - release < OverlayMetrics.pillWorkDelay else { break }
          #expect(next == first, "\(Self.held[index].name) after \(ContinuousClock.now - release)")
          looks += 1
        }
        return looks
      }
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
      try await Self.untilSeen(1) {
        let desk = Desk()
        defer { desk.window.close() }
        _ = try await desk.release()
        try await Task.sleep(for: OverlayMetrics.pillWorkDelay - .milliseconds(100))
        desk.player.send(.dictation(.complete))
        // The check has to be on screen before the delay ends, not only sent.
        _ = try PillStageRig.capture(desk.window)
        guard desk.sinceRelease < OverlayMetrics.pillWorkDelay else { return 0 }
        var looks = 0
        while desk.sinceRelease < OverlayMetrics.pillWorkDelay + .milliseconds(400) {
          #expect(Self.sweep(in: desk.window) == nil)
          looks += 1
          try await Task.sleep(for: .milliseconds(10))
        }
        desk.player.send(.dictation(.idle))
        try await Task.sleep(for: .milliseconds(400))
        #expect(desk.drawn.isEmpty)
        return looks
      }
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
      try await Self.untilSeen(2) {
        let desk = Desk()
        defer { desk.window.close() }
        _ = try await desk.release()
        _ = try await desk.waitForSweep()
        desk.player.send(.dictation(.idle))
        _ = try await desk.release()
        var looks = 0
        while true {
          let sweep = Self.sweep(in: desk.window)
          guard desk.sinceRelease < OverlayMetrics.pillWorkDelay else { break }
          #expect(sweep == nil, "after \(desk.sinceRelease)")
          looks += 1
          try await Task.sleep(for: .milliseconds(10))
        }
        _ = try await desk.waitForSweep()
        return looks
      }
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
      let light = PillFitTests.brightestVoice(try PillStageRig.capture(desk.window))
      #expect(light > 0.4 && light < 0.7)
    }

    static func pixels(_ image: NSBitmapImageRep) -> Data? {
      image.bitmapData.map { Data(bytes: $0, count: image.bytesPerRow * image.pixelsHigh) }
    }
  }
}
