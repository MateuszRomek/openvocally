import Foundation

/// What a dictation says. The pill draws most states without words, so a status is only read out.
enum OverlayActivity: Sendable, Equatable {
  case status(StatusWord)
  case alert(OverlayAlert)
}

/// One or two words. `StaticString` cannot be interpolated, so runtime text such as a transcript
/// cannot become a status word.
struct StatusWord: Sendable, Hashable, ExpressibleByStringLiteral {
  let text: String

  init(stringLiteral value: StaticString) {
    text = value.description
  }
}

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

extension OverlayActivity {
  /// What VoiceOver reads: the status word, or the alert with its keys.
  var accessibilityLabel: String {
    switch self {
    case .status(let word): word.text
    case .alert(let alert): alert.accessibilityLabel
    }
  }
}
