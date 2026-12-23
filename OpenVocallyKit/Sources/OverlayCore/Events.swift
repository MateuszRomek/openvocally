import DictationCore
import Foundation

/// A display the notch can appear on, keyed by its Core Graphics display ID.
package struct DisplayID: Hashable, Sendable {
  package let rawValue: UInt32

  package init(rawValue: UInt32) {
    self.rawValue = rawValue
  }
}

/// Everything the notch reacts to.
package enum NotchEvent: Sendable, Equatable {
  case dictation(DictationPhase)
  case pointer(movedOnto: DisplayID)
  /// The displays that have a menu bar, the only ones the notch may show on.
  case displays(withMenuBar: Set<DisplayID>)
  /// The dictation's saved captures in pick order, after a pick, a finished video or a removal.
  case captures([CaptureItem])
  case video(VideoEvent)
  /// The microphone level in 0...1, sent for every meter reading while recording.
  case level(Float)
  /// The pointer entered or left a shape. Moving between shapes may report the two in any order.
  /// Ignored from the release to the paste, like `captures`.
  case hover(HoverTarget)
  case leave(HoverTarget)
  case tick

  var cause: Cause {
    switch self {
    case .dictation(let phase):
      switch phase {
      case .starting, .recording, .stopping, .failed(.aborted): .key
      case .transcribing, .pasting, .complete, .failed, .awaitingManualPaste, .idle: .arrival
      }
    case .captures, .video(.picked), .video(.started), .video(.ended): .arrival
    case .pointer, .displays, .hover, .leave, .video(.trashPressed), .video(.keepPressed): .pointer
    case .level, .tick: .timer
    }
  }
}

package enum VideoEvent: Sendable, Equatable {
  case picked
  case started(firstFrameAt: Date)
  /// Stopped, discarded, failed or at its length cap. A kept video then arrives in `.captures`.
  case ended
  /// The trash asks first; the host discards the video only on the answer.
  case trashPressed
  case keepPressed
}

package enum HoverTarget: Sendable, Equatable {
  case pill, drop
}

/// Why the scene changed, which decides how the change moves.
package enum Cause: Sendable, CaseIterable {
  case key, pointer, arrival, timer
}
