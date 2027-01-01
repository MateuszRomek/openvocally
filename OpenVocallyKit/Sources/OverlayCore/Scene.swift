import DictationCore
import Foundation

/// The live dictation state the pill shows.
package enum Voice: Sendable, Equatable {
  /// Looks like `recording`: feedback never waits for the mic.
  case starting
  /// Still starting `PillCore.connectingDelay` after the press.
  case connecting
  case recording
  /// Covers both stopping and transcribing.
  case transcribing
  case pasting

  /// Until the release. From there to the paste nothing on the pill moves or answers the pointer: the
  /// wait is short, and a still picture keeps it calm.
  package var isLive: Bool {
    switch self {
    case .starting, .connecting, .recording: true
    case .transcribing, .pasting: false
    }
  }
}

/// A message that stays until the dictation machine moves on.
package enum Notice: Sendable, Equatable {
  case manualPaste(until: HostTime)
  /// Never `.aborted`: a cancel shows nothing.
  case failure(DictationFailureReason)
}

/// A brief confirmation.
package enum Flash: Sendable, Equatable {
  case pasted
}

/// What the pill shows, the highest rank first.
package enum PillLead: Sendable, Equatable {
  case voice(Voice)
  case notice(Notice)
  case flash(Flash)
  #if FEATURE_LEARN_FROM_EDITS
    case offer(WordOffer)
  #endif
}

package struct VideoScene: Sendable, Equatable {
  package enum Face: Sendable, Equatable {
    case voice
    /// Nobody has spoken for `PillCore.silenceDelay`, or the microphone does not record yet.
    case clock
    /// Stop, the clock and the trash, under the pointer.
    case controls
    /// The trash was pressed. It stays until an answer, even when the pointer leaves.
    case discardQuestion
  }

  package let firstFrameAt: Date
  package let face: Face
}

/// The captures collected so far, in the drop beside the pill. It exists only while there is at
/// least one, so it leaves the pill with the first and returns with the last.
package struct CaptureDrop: Sendable, Equatable {
  /// In pick order, never empty.
  package let captures: [CaptureItem]
  package let isListOpen: Bool

  init?(_ captures: [CaptureItem], isListOpen: Bool) {
    guard !captures.isEmpty else { return nil }
    self.captures = captures
    self.isListOpen = isListOpen
  }
}

/// What dictation shows on one display: `lead` and `video` in the pill, `drop` beside it.
package struct PillScene: Sendable, Equatable {
  package let lead: PillLead?
  /// Only while the pill shows a starting, connecting or recording voice. A video can start before
  /// the microphone does.
  package let video: VideoScene?
  /// Only while the pill shows a voice.
  package let drop: CaptureDrop?
  /// The text is not there `PillCore.longWaitDelay` after the release.
  package let isWaitLong: Bool

  init(lead: PillLead?, video: VideoScene? = nil, drop: CaptureDrop? = nil, isWaitLong: Bool = false) {
    self.lead = lead
    self.video = video
    self.drop = drop
    self.isWaitLong = isWaitLong
  }

  package static let hidden = PillScene(lead: nil)

  package var standsStill: Bool {
    if case .voice(let voice) = lead { !voice.isLive } else { false }
  }

  package var isLive: Bool {
    if case .voice(let voice) = lead { voice.isLive } else { false }
  }

  #if FEATURE_LEARN_FROM_EDITS
    var isTyping: Bool {
      if case .offer(let offer) = lead { offer.step == .editing } else { false }
    }
  #endif

  /// It can hold something to press, now or a click ago.
  package var isPressable: Bool {
    #if FEATURE_LEARN_FROM_EDITS
      if case .offer = lead { return true }
    #endif
    return isLive
  }

  package var takesPointer: Bool {
    #if FEATURE_LEARN_FROM_EDITS
      if case .offer(let offer) = lead { return offer.step != .added }
    #endif
    return isLive && (video != nil || drop != nil)
  }
}

/// A scene to show on a display.
package struct PillFrame: Sendable, Equatable {
  package let scene: PillScene
  /// The content is there in the first frame, without a swap.
  package let isInstant: Bool
}
