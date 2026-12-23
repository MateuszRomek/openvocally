import Foundation
import OverlayCore
import SwiftUI

/// The voice leaves the middle and travels outward, one bar after the other. Listening and working
/// blend inside one drawing, so nothing pops between them.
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

  nonisolated static let count = 9
  private static let ink = Color(nsColor: .white)
  private static let barWidth: CGFloat = 3
  private static let pitch: CGFloat = 5.5
  private static let glow = 0.55
  private static let bleed: CGFloat = 8
  /// The texture and the sweep are slow, so neither needs the display's full rate.
  private static let listeningInterval = 1.0 / 60
  private static let workingInterval = 1.0 / 30

  var body: some View {
    Group {
      if isStill {
        // Bars that never move say "working" by dimming.
        bars(Self.stillHeights).opacity(phase == .working ? OverlayMetrics.pillStillWorking : 1)
      } else {
        let interval = phase == .working ? Self.workingInterval : Self.listeningInterval
        TimelineView(.animation(minimumInterval: interval)) { context in
          bars(Self.heights(follower.reading(meter, at: context.date, phase: phase)))
        }
      }
    }
    .frame(width: OverlayMetrics.pillMark.width, height: OverlayMetrics.pillMark.height)
    .accessibilityHidden(true)
  }

  private func bars(_ heights: [Double]) -> some View {
    Canvas { context, size in
      context.translateBy(x: size.width / 2, y: size.height / 2)
      let shapes = heights.enumerated().map { index, value in
        (value, Self.bar(index, value))
      }
      context.drawLayer { glow in
        glow.addFilter(.blur(radius: 4))
        for (value, bar) in shapes where value > 0.25 {
          glow.fill(bar, with: .color(Self.ink.opacity(Self.glow * value)))
        }
      }
      for (value, bar) in shapes {
        context.fill(bar, with: .color(Self.ink.opacity(Self.strength(value))))
      }
    }
    .padding(-Self.bleed)
  }

  private static func strength(_ value: Double) -> Double { (1 + min(1, value * 1.8)) / 2 }

  private static func bar(_ index: Int, _ value: Double) -> Path {
    let height = barWidth + (OverlayMetrics.pillMark.height - barWidth) * value
    let x = CGFloat(index - count / 2) * pitch
    return Path(
      roundedRect: CGRect(x: x - barWidth / 2, y: -height / 2, width: barWidth, height: height),
      cornerRadius: barWidth / 2)
  }

  private static func distance(_ index: Int) -> Double { Double(abs(index - count / 2)) }

  static let stillHeights = (0..<count).map { 0.6 - 0.1 * distance($0) }

  static func heights(_ voice: VoiceTrace.Reading) -> [Double] {
    let sweep = (voice.time * 1.5).truncatingRemainder(dividingBy: 1) * 14 - 3
    return (0..<count).map { index in
      let distance = distance(index)
      let texture = 0.72 + 0.28 * sin(voice.time * 9 + Double(index) * 2.4)
      let spoken = voice.levels[Int(distance)] * (1 - 0.15 * distance) * texture * voice.listening
      let wave = exp(-pow(Double(index) - sweep, 2) / 2.2) * 0.5 * voice.working
      return min(1, spoken + wave)
    }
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
    let working: Double
  }

  private static let step = 1.0 / 120
  private static let lag = 2
  private static let history = lag * (VoiceMark.count / 2) + 1
  /// After a longer pause the mark was off screen, so it starts at the level it finds.
  private static let gap = 0.25

  private var levels: [Double] = []
  private var velocity = 0.0
  private var listening = 0.0
  private var working = 0.0
  private var time = 0.0
  private var lastDate: Date?

  mutating func advance(to date: Date, level: Double, phase: VoiceMark.Phase) {
    let input = phase == .listening ? level : 0
    guard let lastDate, case let elapsed = date.timeIntervalSince(lastDate), (0..<Self.gap).contains(elapsed)
    else {
      levels = Array(repeating: input, count: Self.history)
      velocity = 0
      listening = phase == .listening ? 1 : 0
      working = phase == .working ? 1 : 0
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
    working += ((phase == .working ? 1 : 0) - working) * (1 - exp(-Self.step / 0.1))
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
      listening: listening, working: working)
  }
}

/// Takes the loudness as it comes. Any number of `VoiceMark`s read it, each on its own clock, so a
/// reading invalidates no view.
@MainActor @Observable final class VoiceMeter {
  @ObservationIgnored private(set) var level = 0.0

  /// Send 0 when a recording starts, so it does not open on the last one's level.
  func hear(_ loudness: Float) {
    level = Double(min(1, max(0, loudness)))
  }
}

/// One mark's own trace of the meter. A class, so a frame moves it on without a view update.
@MainActor final class VoiceFollower {
  private var trace = VoiceTrace()

  func reading(_ meter: VoiceMeter, at date: Date, phase: VoiceMark.Phase) -> VoiceTrace.Reading {
    trace.advance(to: date, level: meter.level, phase: phase)
    return trace.reading
  }
}
