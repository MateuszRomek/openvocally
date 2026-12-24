import Accelerate

public struct AudioLevels: Sendable, Equatable {
  /// Whether something is heard at all. A normal voice pins it at 1.
  public let level: Float
  /// How loud the voice is in 0...1: it follows syllables and rests at 0 in a room without speech.
  public let loudness: Float

  static let silent = AudioLevels(level: 0, loudness: 0)
}

/// Reproduces a WebAudio analyser with fftSize 1024, smoothing 0.45 and byte dB scaling from
/// -100 to -30 dB. It analyses at the device rate. The constants were tuned at 44.1 or 48 kHz; on a
/// 16 or 24 kHz Bluetooth mic the 1024-sample window covers more time, so the tuned constants read
/// differently there.
struct LevelMeter {
  static let fftSize = 1024
  static let earlySession: Duration = .milliseconds(900)
  private static let smoothing: Float = 0.45
  private static let minDecibels: Float = -100
  private static let maxDecibels: Float = -30
  /// Twice for the negative frequencies, over the mean square of the Blackman window, so a sum of
  /// squared magnitudes is the mean square of the samples.
  private static let powerScale: Float = 2 / 0.3046

  private var meterLevel: Float = 0
  private var noiseFloor: Float = 0.015
  private var speechActivity: Float = 0
  private var loudness = VoiceLoudness()
  private var smoothed = [Float](repeating: 0, count: fftSize / 2)
  private let window = vDSP.window(
    ofType: Float.self, usingSequence: .blackman, count: fftSize, isHalfWindow: false)
  private let fft = vDSP.FFT(log2n: vDSP_Length(10), radix: .radix2, ofType: DSPSplitComplex.self)

  /// `samples` holds the newest `fftSize` samples at `sampleRate`; fewer are zero-padded in front.
  mutating func analyze(samples: some Collection<Float>, sampleRate: Double, elapsed: Duration) -> AudioLevels
  {
    var frame = [Float](repeating: 0, count: Self.fftSize)
    let tail = samples.suffix(Self.fftSize)
    frame.replaceSubrange((Self.fftSize - tail.count)..., with: tail)

    let rms = vDSP.rootMeanSquare(frame)
    let magnitudes = magnitudes(frame)
    let speech = Self.speechBins(sampleRate: sampleRate)
    let speechEnergy = Self.speechEnergy(frequencyBytes(magnitudes)[speech])
    let speechDetected = speechEnergy > noiseFloor * 1.22 + 0.008
    let floorBlend: Float = speechDetected ? 0.004 : 0.08
    noiseFloor = noiseFloor * (1 - floorBlend) + speechEnergy * floorBlend

    let gatedSpeech = clamp01((speechEnergy - (noiseFloor + 0.006)) * 7.8)
    if gatedSpeech > speechActivity {
      speechActivity = speechActivity * 0.52 + gatedSpeech * 0.48
    } else {
      speechActivity = speechActivity * 0.84 + gatedSpeech * 0.16
    }

    let isEarly = elapsed < Self.earlySession
    let next =
      isEarly
      ? clamp01(max(clamp01(rms * 3.1), speechActivity * 0.86))
      : clamp01(max(clamp01(rms * 2.2) * 0.4, speechActivity))
    if next > meterLevel {
      meterLevel = meterLevel * 0.5 + next * 0.5
    } else {
      meterLevel = meterLevel * 0.88 + next * 0.12
    }

    let power = vDSP.sumOfSquares(magnitudes[speech]) * Self.powerScale
    return AudioLevels(level: meterLevel, loudness: loudness.hear(power: power))
  }

  /// Blackman window, then |X| / N.
  private func magnitudes(_ frame: [Float]) -> [Float] {
    let half = Self.fftSize / 2
    let windowed = vDSP.multiply(frame, window)
    var real = [Float](repeating: 0, count: half)
    var imaginary = [Float](repeating: 0, count: half)
    var magnitudes = [Float](repeating: 0, count: half)
    real.withUnsafeMutableBufferPointer { realBuffer in
      imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
        guard let realBase = realBuffer.baseAddress, let imaginaryBase = imaginaryBuffer.baseAddress else {
          return
        }
        var split = DSPSplitComplex(realp: realBase, imagp: imaginaryBase)
        windowed.withUnsafeBytes { raw in
          raw.withMemoryRebound(to: DSPComplex.self) { complex in
            vDSP.convert(interleavedComplexVector: Array(complex), toSplitComplexVector: &split)
          }
        }
        fft?.forward(input: split, output: &split)
        // vDSP's packed real FFT puts the Nyquist term in imagp[0]; the analyser drops it.
        imaginaryBase[0] = 0
        vDSP.absolute(split, result: &magnitudes)
      }
    }
    // vDSP's forward real FFT is scaled by 2 relative to the DFT.
    return vDSP.multiply(1 / (2 * Float(Self.fftSize)), magnitudes)
  }

  /// What AnalyserNode.getByteFrequencyData returns: time smoothing, then dB mapped onto 0...255.
  private mutating func frequencyBytes(_ magnitudes: [Float]) -> [UInt8] {
    for (index, magnitude) in magnitudes.enumerated() {
      smoothed[index] =
        Self.smoothing * smoothed[index] + (1 - Self.smoothing) * (magnitude.isFinite ? magnitude : 0)
    }
    let range = Self.maxDecibels - Self.minDecibels
    return smoothed.map { value in
      let decibels = 20 * log10(value)
      let scaled = (255 / range) * (decibels - Self.minDecibels)
      guard scaled.isFinite else { return 0 }
      return UInt8(min(255, max(0, scaled.rounded(.down))))
    }
  }

  private static func speechBins(sampleRate: Double) -> Range<Int> {
    let binCount = fftSize / 2
    let toBin = { (hz: Double) in
      min(binCount - 1, max(0, Int((hz / (sampleRate / 2) * Double(binCount)).rounded(.down))))
    }
    let start = toBin(180)
    return start..<min(max(start + 1, toBin(3600)), binCount)
  }

  private static func speechEnergy(_ bytes: ArraySlice<UInt8>) -> Float {
    let sum = bytes.reduce(Float(0)) { $0 + Float($1) }
    return pow(sum / Float(bytes.count) / 255, 0.8)
  }
}

private func clamp01(_ value: Float) -> Float {
  guard value.isFinite else { return 0 }
  return min(1, max(0, value))
}
