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

/// What the pill shows. A voice outranks a notice, and a notice outranks a flash.
package enum PillLead: Sendable, Equatable {
  case voice(Voice)
  case notice(Notice)
  case flash(Flash)
}

/// How much room the pill takes, smallest first.
package enum Footprint: Int, Comparable, CaseIterable, Sendable {
  case hidden, pill, notice

  package static func < (lhs: Footprint, rhs: Footprint) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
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

/// What sets the pill's width. It holds still through a whole video, whatever the video's face.
package enum PillForm: Sendable, Equatable {
  case hidden, voice, connecting, video, check, notice
}

/// What dictation shows on one display: `lead` and `video` in the pill, `drop` beside it.
package struct PillScene: Sendable, Equatable {
  package let lead: PillLead?
  /// Only while the pill shows a starting, connecting or recording voice. A video can start before
  /// the microphone does.
  package let video: VideoScene?
  /// Only while the pill shows a voice.
  package let drop: CaptureDrop?

  init(lead: PillLead?, video: VideoScene? = nil, drop: CaptureDrop? = nil) {
    self.lead = lead
    self.video = video
    self.drop = drop
  }

  package static let hidden = PillScene(lead: nil)

  package var form: PillForm {
    switch lead {
    case nil: .hidden
    case .voice where video != nil: .video
    case .voice(.connecting): .connecting
    case .voice: .voice
    case .flash: .check
    case .notice: .notice
    }
  }

  package var standsStill: Bool {
    if case .voice(let voice) = lead { !voice.isLive } else { false }
  }

  package var isLive: Bool {
    if case .voice(let voice) = lead { voice.isLive } else { false }
  }

  package var takesPointer: Bool { isLive && (video != nil || drop != nil) }

  package var footprint: Footprint {
    switch lead {
    case nil: .hidden
    case .voice, .flash: .pill
    case .notice: .notice
    }
  }
}

/// A scene to show on a display and how to move into it.
package struct PillFrame: Sendable, Equatable {
  package let scene: PillScene
  package let motion: MotionCue
}

/// The frames one event produced, empty when nothing visible changed.
package struct PillOutcome: Sendable, Equatable {
  package let frames: [DisplayID: PillFrame]
}
