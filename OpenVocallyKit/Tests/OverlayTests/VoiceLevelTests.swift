import AVFoundation
import DictationCore
import Foundation
import Testing

@testable import AudioCapture
@testable import Overlay
@testable import OverlayCore

/// Recorded speech through the meter the app ships, read every 50 ms as in a dictation.
struct VoiceLevelTests {
  static let rate = 48_000.0
  static let hop = 2400
  static let noises: [Float] = [-80, -60, -50]

  /// The 16 kHz fixture at the rate of a Mac's microphone.
  static func speech(_ name: String = "en-short") throws -> [Float] {
    let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(
      path: "../../../scripts/fixtures")
    let file = try AVAudioFile(forReading: folder.appending(path: name + ".wav"))
    let buffer = try #require(
      AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
    try file.read(into: buffer)
    let data = try #require(buffer.floatChannelData?[0])
    let samples = UnsafeBufferPointer(start: data, count: Int(buffer.frameLength))
    try #require(file.processingFormat.sampleRate * 3 == rate)
    return zip(samples, samples.dropFirst()).flatMap { a, b in [a, a + (b - a) / 3, a + (b - a) * 2 / 3] }
  }

  static func silence(_ seconds: Double) -> [Float] { Array(repeating: 0, count: Int(seconds * rate)) }

  /// The same noise in every run, `decibels` below full scale.
  static func adding(_ decibels: Float, to samples: [Float], gain: Float = 1) -> [Float] {
    var state: UInt64 = 42
    let amplitude = pow(10, decibels / 20) * Float(3).squareRoot()
    return samples.map { sample in
      state ^= state << 13
      state ^= state >> 7
      state ^= state << 17
      return sample * gain + amplitude * (Float(state >> 40) / Float(1 << 23) - 1)
    }
  }

  static func readings(_ samples: [Float]) -> [Float] {
    var meter = LevelMeter()
    return stride(from: hop, through: samples.count, by: hop).map { end in
      meter.analyze(
        samples: samples[max(0, end - LevelMeter.fftSize)..<end], sampleRate: rate,
        elapsed: .seconds(Double(end) / rate)
      ).loudness
    }
  }

  /// The readings whose speech, without noise, is within 20 dB of its loudest.
  static func voiced(_ samples: [Float]) -> [Int] {
    let power = stride(from: hop, through: samples.count, by: hop).map { end in
      samples[max(0, end - LevelMeter.fftSize)..<end].reduce(Float(0)) { $0 + $1 * $1 }
    }
    let loudest = power.max() ?? 0
    return power.indices.filter { power[$0] > loudest / 100 }
  }

  static func percentile(_ values: [Float], _ share: Double) -> Float {
    values.sorted()[Int(share * Double(values.count - 1))]
  }

  @Test(arguments: noises, [Float(1), 0.3, 0.1])
  func `speech fills most of the range on any microphone and its syllables show`(
    noise: Float, gain: Float
  ) throws {
    let speech = try Self.speech()
    let readings = Self.readings(Self.adding(noise, to: speech, gain: gain))
    let heard = Self.voiced(speech).map { readings[$0] }
    #expect(Self.percentile(heard, 0.9) > 0.75)
    #expect(Self.percentile(heard, 0.5) > 0.6)
    #expect(Self.percentile(heard, 0.9) - Self.percentile(heard, 0.1) > 0.4)
  }

  @Test(arguments: noises)
  func `a quieter voice reads lower, between recordings and more so within one`(noise: Float) throws {
    let speech = try Self.speech()
    let voiced = Self.voiced(speech)
    func median(_ readings: [Float], from start: Int = 0) -> Float {
      Self.percentile(voiced.map { readings[start + $0] }, 0.5)
    }
    let medians = [Float(1), 0.3, 0.1].map { gain in
      median(Self.readings(Self.adding(noise, to: speech, gain: gain)))
    }
    #expect(medians[0] > medians[1] + 0.04)
    #expect(medians[1] > medians[2] + 0.04)
    let hops = speech.count / Self.hop
    let whole = Array(speech.prefix(hops * Self.hop))
    let both = Self.readings(Self.adding(noise, to: whole + whole.map { $0 * 0.3 }))
    #expect(median(both) > median(both, from: hops) + 0.15)
  }

  @Test(arguments: noises)
  func `a room without speech rests at zero and reads as silence`(noise: Float) {
    let readings = Self.readings(Self.adding(noise, to: Self.silence(10)))
    #expect(readings.allSatisfy { $0 <= NotchCore.speechThreshold })
    #expect(readings.dropFirst(20).allSatisfy { $0 < 0.05 })
  }

  @Test func `a noise that starts in the middle of a recording is forgotten within 1.5 s`() {
    let quiet = Self.adding(-60, to: Self.silence(5))
    let readings = Self.readings(quiet + Self.adding(-40, to: Self.silence(10)))
    let start = quiet.count / Self.hop
    #expect(readings[start..<start + 5].contains { $0 > NotchCore.speechThreshold })
    #expect(readings[(start + 30)...].allSatisfy { $0 < 0.05 })
  }

  @Test(arguments: noises, [Float(1), 0.1])
  func `a video's clock shows in a pause and the next word takes it back`(noise: Float, gain: Float) throws {
    let speech = try Self.speech()
    let samples = speech + Self.silence(3) + speech
    let voiced = Self.voiced(samples)
    let next = try #require(voiced.first { $0 * Self.hop > speech.count + Int(2 * Self.rate) })
    let last = try #require(voiced.last { $0 < next })
    let faces = try Self.faces(Self.readings(Self.adding(noise, to: samples, gain: gain)))
    let first = try #require(voiced.first)
    #expect(faces[first...last].allSatisfy { $0 == .voice })
    let clock = try #require(faces[last...].firstIndex(of: .clock))
    #expect((12...17).contains(clock - last), "after \(clock - last)")
    #expect(faces[clock..<next].allSatisfy { $0 == .clock })
    #expect(faces[next...(next + 1)].contains(.voice))
  }

  /// What a running video shows after each reading.
  static func faces(_ readings: [Float]) throws -> [VideoScene.Face] {
    var core = NotchCore()
    let display = DisplayID(rawValue: 0)
    var now = HostTime.now()
    let events: [NotchEvent] = [
      .displays(withMenuBar: [display]), .pointer(movedOnto: display),
      .dictation(.starting(.pushToTalk)), .dictation(.recording(.pushToTalk)), .video(.picked),
      .video(.started(firstFrameAt: Date(timeIntervalSince1970: 0))),
    ]
    for event in events { _ = core.send(event, at: now) }
    return try readings.map { reading in
      now = now.advanced(by: .milliseconds(50))
      _ = core.send(.level(reading), at: now)
      return try #require(core.scene.video?.face)
    }
  }
}
