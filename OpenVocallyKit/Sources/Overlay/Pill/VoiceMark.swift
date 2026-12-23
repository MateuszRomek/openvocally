import Foundation
import OverlayCore
import SwiftUI

/// The voice leaves the middle and travels outward, one bar after the other.
///
/// A drawing in this process slows the speech model that runs beside it. So from the release on the
/// mark holds its last bars and draws nothing, and a wait that gets long is animated by the render
/// server (`VoiceSweep`).
struct VoiceMark: View {
  enum Phase: Equatable {
    case listening, working
    case leaving

    init(_ voice: Voice) {
      switch voice {
      case .starting, .connecting, .recording: self = .listening
      case .transcribing, .pasting: self = .working
      }
    }
  }

  let phase: Phase
  let isStill: Bool
  @Environment(VoiceMeter.self) private var meter
  @State private var follower = VoiceFollower()
  @State private var isWaitLong = false
  @Environment(\.isSwappedOut) private var isSwappedOut

  nonisolated static let count = 9
  static let barWidth: CGFloat = 3
  static let pitch: CGFloat = 5.5
  /// The texture is slow, so it does not need the display's full rate.
  private static let interval = 1.0 / 60

  var body: some View {
    Group {
      if isStill {
        // Bars that never move say "working" by dimming.
        VoiceBars(heights: Self.stillHeights)
          .opacity(phase == .working ? OverlayMetrics.pillStillWorking : 1)
      } else if isWaitLong, phase != .listening {
        VoiceSweep(held: follower.heights)
      } else {
        TimelineView(.animation(minimumInterval: Self.interval, paused: phase == .working)) { context in
          VoiceBars(heights: follower.heights(meter, at: context.date, phase: phase)).equatable()
        }
      }
    }
    .frame(width: OverlayMetrics.pillMark.width, height: OverlayMetrics.pillMark.height)
    .accessibilityHidden(true)
    .task(id: isWaiting) {
      guard isWaiting else { return }
      try? await Task.sleep(for: OverlayMetrics.pillWorkDelay)
      if !Task.isCancelled { isWaitLong = true }
    }
    .onChange(of: phase) { if phase != .leaving { isWaitLong = false } }
  }

  private var isWaiting: Bool { phase == .working && !isStill && !isSwappedOut }

  static func strength(_ value: Double) -> Double { (1 + min(1, value * 1.8)) / 2 }

  static func barHeight(_ value: Double) -> CGFloat {
    barWidth + (OverlayMetrics.pillMark.height - barWidth) * value
  }

  static func distance(_ index: Int) -> Double { Double(abs(index - count / 2)) }

  static let stillHeights = (0..<count).map { 0.6 - 0.1 * distance($0) }

  static func heights(_ voice: VoiceTrace.Reading) -> [Double] {
    (0..<count).map { index in
      let distance = distance(index)
      let texture = 0.72 + 0.28 * sin(voice.time * 9 + Double(index) * 2.4)
      return min(1, voice.levels[Int(distance)] * (1 - 0.15 * distance) * texture * voice.listening)
    }
  }
}

/// Equatable, so bars that hold still are not drawn again.
private struct VoiceBars: View, Equatable {
  let heights: [Double]
  @Environment(VoiceMeter.self) private var meter

  private static let ink = Color(nsColor: .white)
  private static let bleed: CGFloat = 8

  nonisolated static func == (left: Self, right: Self) -> Bool { left.heights == right.heights }

  var body: some View {
    Canvas { context, size in
      meter.onDraw?(heights)
      context.translateBy(x: size.width / 2, y: size.height / 2)
      let shapes = heights.enumerated().map { index, value in
        (value, Self.bar(index, value))
      }
      context.drawLayer { glow in
        glow.addFilter(.blur(radius: OverlayMetrics.pillGlowRadius))
        for (value, bar) in shapes where value > OverlayMetrics.pillGlowFrom {
          glow.fill(bar, with: .color(Self.ink.opacity(OverlayMetrics.pillGlow * value)))
        }
      }
      for (value, bar) in shapes {
        context.fill(bar, with: .color(Self.ink.opacity(VoiceMark.strength(value))))
      }
    }
    .padding(-Self.bleed)
  }

  private static func bar(_ index: Int, _ value: Double) -> Path {
    let width = VoiceMark.barWidth
    let height = VoiceMark.barHeight(value)
    let x = CGFloat(index - VoiceMark.count / 2) * VoiceMark.pitch
    return Path(
      roundedRect: CGRect(x: x - width / 2, y: -height / 2, width: width, height: height),
      cornerRadius: width / 2)
  }
}

/// The microphone level smoothed over time, 120 times a second whatever the display draws: quick to
/// hear, slow to let go.
struct VoiceTrace {
  struct Reading: Equatable {
    let time: Double
    /// The level at each distance from the middle bar, each a little older than the last.
    let levels: [Double]
    let listening: Double
  }

  private static let step = 1.0 / 120
  private static let lag = 2
  private static let history = lag * (VoiceMark.count / 2) + 1
  /// After a longer pause the mark was off screen, so it starts at the level it finds.
  private static let gap = 0.25

  private var levels = Array(repeating: 0.0, count: VoiceTrace.history)
  private var velocity = 0.0
  private var listening = 0.0
  private var time = 0.0
  private var lastDate: Date?
  private var isHeld = false

  /// Working hears nothing and stands still. What comes after goes on from the bars it held.
  mutating func advance(to date: Date, level: Double, phase: VoiceMark.Phase) {
    guard phase != .working else {
      isHeld = true
      return
    }
    if isHeld, lastDate != nil { lastDate = date }
    isHeld = false
    let input = phase == .listening ? level : 0
    guard let lastDate, case let elapsed = date.timeIntervalSince(lastDate), (0..<Self.gap).contains(elapsed)
    else {
      levels = Array(repeating: input, count: Self.history)
      velocity = 0
      listening = phase == .listening ? 1 : 0
      time = 0
      self.lastDate = date
      return
    }
    let steps = Int(elapsed / Self.step)
    for _ in 0..<steps { tick(input, phase) }
    self.lastDate = lastDate.addingTimeInterval(Double(steps) * Self.step)
  }

  private mutating func tick(_ input: Double, _ phase: VoiceMark.Phase) {
    listening += ((phase == .listening ? 1 : 0) - listening) * (1 - exp(-Self.step / 0.06))
    let level = levels.last ?? 0
    let stiffness = input > level ? 32.0 : 10.0
    let offset = level - input
    let pull = velocity + stiffness * offset
    let decay = exp(-stiffness * Self.step)
    levels.append(input + (offset + pull * Self.step) * decay)
    levels.removeFirst(levels.count - Self.history)
    velocity = (velocity - stiffness * pull * Self.step) * decay
    time += Self.step
  }

  var reading: Reading {
    Reading(
      time: time, levels: (0...VoiceMark.count / 2).map { levels.dropLast($0 * Self.lag).last ?? 0 },
      listening: listening)
  }
}

/// Takes the loudness as it comes. Any number of `VoiceMark`s read it, each on its own clock, so a
/// reading invalidates no view.
@MainActor @Observable final class VoiceMeter {
  @ObservationIgnored private(set) var level = 0.0
  /// Hears the heights of every drawing of the bars, for a test that counts them.
  @ObservationIgnored var onDraw: (([Double]) -> Void)?

  /// Send 0 when a recording starts, so it does not open on the last one's level.
  func hear(_ loudness: Float) {
    level = Double(min(1, max(0, loudness)))
  }
}

/// One mark's own trace of the meter. A class, so a frame moves it on without a view update.
@MainActor final class VoiceFollower {
  private var trace = VoiceTrace()

  var heights: [Double] { VoiceMark.heights(trace.reading) }

  func heights(_ meter: VoiceMeter, at date: Date, phase: VoiceMark.Phase) -> [Double] {
    trace.advance(to: date, level: meter.level, phase: phase)
    return heights
  }
}
