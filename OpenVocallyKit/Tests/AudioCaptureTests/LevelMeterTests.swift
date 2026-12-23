import AVFoundation
import CoreMedia
import DictationCore
import Foundation
import Testing

@testable import AudioCapture

struct LevelMeterTests {
  private let rate = 48_000.0

  private func sine(hz: Double, amplitude: Float) -> [Float] {
    (0..<LevelMeter.fftSize).map { amplitude * Float(sin(2 * .pi * hz * Double($0) / rate)) }
  }

  @Test func `silence reads as zero`() {
    var meter = LevelMeter()
    let silence = [Float](repeating: 0, count: LevelMeter.fftSize)
    var levels = AudioLevels.silent
    for _ in 0..<5 { levels = meter.analyze(samples: silence, sampleRate: rate, elapsed: .seconds(2)) }
    #expect(levels.level < 0.001)
    #expect(levels.loudness == 0)
  }

  @Test func `a spoken-level tone reads well above silence`() {
    var meter = LevelMeter()
    let tone = sine(hz: 1000, amplitude: 0.1)
    var levels = AudioLevels.silent
    for _ in 0..<5 { levels = meter.analyze(samples: tone, sampleRate: rate, elapsed: .seconds(2)) }
    #expect(levels.level > 0.2)
  }

  @Test(arguments: [0.0, 0.01, 0.3, 1.0])
  func `both readings stay in 0 to 1`(amplitude: Float) {
    var meter = LevelMeter()
    for elapsed in [Duration.zero, .seconds(2)] {
      let levels = meter.analyze(
        samples: sine(hz: 440, amplitude: amplitude), sampleRate: rate, elapsed: elapsed)
      #expect((0...1).contains(levels.loudness))
      #expect((0...1).contains(levels.level))
    }
  }

  @Test func `a short buffer is padded, not rejected`() {
    var meter = LevelMeter()
    let tone = Array(sine(hz: 1000, amplitude: 0.1).prefix(600))
    let levels = meter.analyze(samples: tone, sampleRate: rate, elapsed: .zero)
    #expect(levels.loudness > 0.2)
  }

  @Test func `a broken sample reads as silence`() {
    var meter = LevelMeter()
    let broken = [Float](repeating: .nan, count: LevelMeter.fftSize)
    #expect(meter.analyze(samples: broken, sampleRate: rate, elapsed: .zero).loudness == 0)
    let next = meter.analyze(samples: sine(hz: 1000, amplitude: 0.1), sampleRate: rate, elapsed: .zero)
    #expect(next.loudness > 0.5)
  }
}
