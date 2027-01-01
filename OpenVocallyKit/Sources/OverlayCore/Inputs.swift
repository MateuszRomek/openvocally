import CoreGraphics
import DictationCore
import Foundation

/// A live dictation. Its captures and video live here, so they end with it.
struct DictationInput: Sendable, Equatable {
  var voice: Voice
  /// Set while `voice` is `.starting` or `.connecting`, to time the connecting deadline.
  var startedAt: HostTime?
  /// Set from the release on, to time the long wait.
  var releasedAt: HostTime?
  var isWaitLong = false
  /// When speech was last heard, or when recording began.
  var heardAt: HostTime?
  var isQuiet = false
  var captures: [CaptureItem] = []
  var video = VideoInput.none
}

enum VideoInput: Sendable, Equatable {
  case none
  case awaitingFirstFrame
  case recording(since: Date, asksToDiscard: Bool)
}

struct HoverInput: Sendable, Equatable {
  let target: HoverTarget
  /// Set once the pointer has left: the hover ends then, unless the pointer comes back.
  var endsAt: HostTime?
}

/// The pill's inputs, grouped by the source that changes them.
struct PillInputs: Sendable, Equatable {
  var dictation: DictationInput?
  var notice: Notice?
  var flash: Flash?
  #if FEATURE_LEARN_FROM_EDITS
    var offer: WordOffer?
    /// Where the word is being typed. The pill stays there, or it would leave its text field behind.
    var typingDisplay: CGDirectDisplayID?
  #endif
  var hover: HoverInput?
  var pointerDisplay: CGDirectDisplayID?
  var menuBarDisplays: Set<CGDirectDisplayID> = []
}
