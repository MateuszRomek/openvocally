import DictationCore
import Foundation

/// The live dictation state the strip shows.
package enum Voice: Sendable, Equatable {
  /// Pulse bars under "Recording": feedback never waits for the mic.
  case starting
  /// Still starting `NotchCore.connectingDelay` after the press.
  case connecting
  case recording
  /// Covers both stopping and transcribing.
  case transcribing
  case pasting

  /// Until the release. From there to the paste nothing on the pill moves or answers the pointer,
  /// because a drawing in this process slows the speech model beside it.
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

/// What leads the strip. A voice outranks a notice, and a notice outranks a flash.
package enum StripLead: Sendable, Equatable {
  case voice(Voice)
  case notice(Notice)
  case flash(Flash)
}

/// How much room the notch takes, smallest first.
package enum Footprint: Int, Comparable, CaseIterable, Sendable {
  case hidden, strip, noticeStrip

  package static func < (lhs: Footprint, rhs: Footprint) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}

package struct VideoScene: Sendable, Equatable {
  package enum Face: Sendable, Equatable {
    case voice
    /// Nobody has spoken for `NotchCore.silenceDelay`, or the microphone does not record yet.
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

/// What sets the pill's width. It holds still through a whole video, whatever the video's face.
package enum PillForm: Sendable, Equatable {
  case hidden, voice, connecting, video, check, notice
}

/// What dictation shows on one display: `strip` and `video` in the pill, `drop` beside it.
package struct NotchScene: Sendable, Equatable {
  package let strip: StripLead?
  /// Only while the strip shows a starting, connecting or recording voice. A video can start before
  /// the microphone does.
  package let video: VideoScene?
  /// Only while the strip shows a voice.
  package let drop: CaptureDrop?

  init(strip: StripLead?, video: VideoScene? = nil, drop: CaptureDrop? = nil) {
    self.strip = strip
    self.video = video
    self.drop = drop
  }

  package static let hidden = NotchScene(strip: nil)

  package var form: PillForm {
    switch strip {
    case nil: .hidden
    case .voice where video != nil: .video
    case .voice(.connecting): .connecting
    case .voice: .voice
    case .flash: .check
    case .notice: .notice
    }
  }

  package var standsStill: Bool {
    if case .voice(let voice) = strip { !voice.isLive } else { false }
  }

  /// There is something to press or to open. Without it the pill lets every click through.
  package var takesPointer: Bool {
    guard case .voice(let voice) = strip, voice.isLive else { return false }
    return video != nil || drop != nil
  }

  package var footprint: Footprint {
    switch strip {
    case nil: .hidden
    case .voice, .flash: .strip
    case .notice: .noticeStrip
    }
  }
}

/// A scene to show on a display and how to move into it.
package struct NotchFrame: Sendable, Equatable {
  package let scene: NotchScene
  package let motion: MotionCue
}

/// The frames one event produced, empty when nothing visible changed.
package struct NotchOutcome: Sendable, Equatable {
  package let frames: [DisplayID: NotchFrame]
}
