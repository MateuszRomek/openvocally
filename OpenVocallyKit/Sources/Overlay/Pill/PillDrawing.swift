import AppKit
import DesignSystem
import DictationCore
import Foundation
import OverlayCore
import SwiftUI

enum PillContent: Equatable {
  case voice(VoiceMark.Phase, VideoScene?)
  case connecting
  case check
  case notice(OverlayActivity)
}

/// One `NotchFrame` as the pill draws it, resolved once when the frame arrives.
///
/// On the way out the pill and the drop still show what they held, so each drawing is made from the
/// one before it.
@MainActor struct PillDrawing: Equatable {
  let scene: NotchScene
  let motion: MotionCue
  let content: PillContent?
  let accessibilityLabel: String
  /// The pill's width at rest. Hidden is as wide as it is high, so the pill leaves as a drop.
  let width: CGFloat
  /// Outlives `scene.drop` while the drop flows back.
  let captures: [CaptureTally.Item]
  let isNewDrop: Bool

  static let hidden = PillDrawing()

  private init() {
    scene = .hidden
    motion = .content
    content = nil
    accessibilityLabel = ""
    width = OverlayMetrics.pillHeight
    captures = []
    isNewDrop = false
  }

  /// `now` and `hostNow` convert the manual paste deadline from the dictation clock.
  init(
    _ frame: NotchFrame, after previous: PillDrawing = .hidden, now: Date = .now, hostNow: HostTime = .now()
  ) {
    scene = frame.scene
    motion = frame.motion
    captures = scene.drop?.captures ?? previous.captures
    isNewDrop = previous.scene.drop == nil && scene.drop != nil
    let activity = scene.strip.flatMap { OverlayActivity(lead: $0, now: now, hostNow: hostNow) }
    accessibilityLabel = activity?.accessibilityLabel ?? ""
    content =
      switch scene.strip {
      case nil: previous.content?.leaving
      case .voice(.connecting) where scene.video == nil: .connecting
      case .voice(let voice): .voice(VoiceMark.Phase(voice), scene.video)
      case .flash: .check
      case .notice: activity.map(PillContent.notice)
      }
    width = scene == .hidden ? OverlayMetrics.pillHeight : content?.restingWidth ?? OverlayMetrics.pillHeight
  }

  var isShown: Bool { scene != .hidden }

  /// A press's feedback is at full opacity in its first frame, and so is a pill that just came.
  /// A press during the check resizes nothing in the core's terms, so its cue alone does not say so.
  var answersAtOnce: Bool {
    scene.strip == .voice(.starting) || motion == .appear || motion == .keyboard
  }

  /// The core never hides on a content cue. Only prewarming does, and that must not play as an exit.
  var isPrewarmed: Bool { !isShown && motion == .content }

  var dropSize: CGSize {
    guard let drop = scene.drop, drop.isListOpen else {
      return CGSize(width: OverlayMetrics.pillHeight, height: OverlayMetrics.pillHeight)
    }
    return CaptureDropList.size(rows: drop.captures.count)
  }
}

extension PillContent {
  fileprivate var leaving: PillContent {
    if case .voice = self { .voice(.leaving, nil) } else { self }
  }

  @MainActor fileprivate var restingWidth: CGFloat {
    switch self {
    case .voice(_, nil): OverlayMetrics.pillMark.width + 2 * OverlayMetrics.pillInset
    case .voice: OverlayMetrics.pillVideoWidth
    case .check: OverlayMetrics.pillHeight
    case .connecting: Self.measure(PillWord.connecting)
    case .notice(let activity): Self.measure(PillNotice(activity: activity))
    }
  }

  @MainActor private static func measure(_ content: some View) -> CGFloat {
    NSHostingView(rootView: content).fittingSize.width.rounded(.up) + 2 * OverlayMetrics.pillInset
  }
}
