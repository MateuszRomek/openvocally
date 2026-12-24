import DictationCore
import Foundation

/// A display the pill can appear on, keyed by its Core Graphics display ID.
package struct DisplayID: Hashable, Sendable {
  package let rawValue: UInt32

  package init(rawValue: UInt32) {
    self.rawValue = rawValue
  }
}

/// Everything the pill reacts to.
package enum PillEvent: Sendable, Equatable {
  case dictation(DictationPhase)
  case pointer(movedOnto: DisplayID)
  /// The displays that have a menu bar, the only ones the pill may show on.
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

  /// A key press or its release, which the pill answers at once.
  var isKey: Bool {
    switch self {
    case .dictation(.starting), .dictation(.recording), .dictation(.stopping), .dictation(.failed(.aborted)):
      true
    default: false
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
