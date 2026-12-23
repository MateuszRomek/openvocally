import Accelerate

/// How loud the voice is in 0...1, from the power of the speech band. It adapts to the room and to
/// the microphone, both slower than a phrase, so syllables and pauses stay visible.
struct VoiceLoudness {
  private static let silentDecibels: Float = -100
  /// About 1.3 s: the app reads about 18 times a second. Speech dips between words more often than that, steady noise never does.
  private static let roomReadings = 24
  private static let roomMargin: Float = 6
  private static let span: Float = 26
  private static let minimumSpan: Float = 12
  /// A quiet microphone moves the top only this share of the way, so it still reads a bit lower.
  private static let adaptation: Float = 0.8
  private static let loudest: Float = -6
  private static let attack: Float = 0.3
  /// A time constant of about 5.5 s at 18 readings a second, so a sentence that trails off still falls.
  private static let release: Float = 0.01

  private var recent = [Float](repeating: -60, count: roomReadings)
  private var next = 0
  private var peak: Float = -35

  mutating func hear(power: Float) -> Float {
    let decibels = power.isFinite ? max(Self.silentDecibels, 10 * log10(power)) : Self.silentDecibels
    recent[next] = decibels
    next = (next + 1) % Self.roomReadings
    let room = vDSP.minimum(recent) + Self.roomMargin
    if decibels > room {
      peak += (decibels - peak) * (decibels > peak ? Self.attack : Self.release)
    }
    let top = max(Self.loudest + (peak - Self.loudest) * Self.adaptation, room + Self.minimumSpan)
    let bottom = max(room, top - Self.span)
    return min(1, max(0, (decibels - bottom) / (top - bottom)))
  }
}
