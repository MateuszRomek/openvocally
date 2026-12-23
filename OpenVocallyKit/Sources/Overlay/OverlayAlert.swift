import Foundation

/// One short line from a fixed copy table. `StaticString` keeps runtime text, such as
/// a transcript, out of the overlay.
struct OverlayAlert: Sendable, Equatable {
  let message: String
  let keys: [String]
  /// Something went wrong, so a warning sign leads the message.
  let needsAttention: Bool
  let countdown: Countdown?
  /// The key caps are drawn, not spoken, so VoiceOver hears them after the message.
  let accessibilityLabel: String

  init(
    _ message: StaticString, keys: [String] = [], needsAttention: Bool = false, countdown: Countdown? = nil
  ) {
    let text = message.description
    self.message = text
    self.keys = keys
    self.needsAttention = needsAttention
    self.countdown = countdown
    self.accessibilityLabel =
      keys.isEmpty ? text : "\(text) \(keys.joined(separator: " "))"
  }
}

/// A window that closes at a wall-clock time. Any producer can build one without knowing
/// the dictation clock.
struct Countdown: Sendable, Equatable {
  let ends: Date
  let total: Duration
}
