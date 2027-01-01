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
  case notice(OverlayAlert)
  #if FEATURE_LEARN_FROM_EDITS
    case offer(OfferLine)
  #endif
}

/// One `PillFrame` as the pill draws it, resolved once when the frame arrives.
///
/// On the way out the pill and the drop still show what they held, so each drawing is made from the
/// one before it.
@MainActor struct PillDrawing: Equatable {
  let scene: PillScene
  let isInstant: Bool
  /// Only `hidden`: a pill hidden by prewarming must not play an exit.
  let isPrewarmed: Bool
  let content: PillContent?
  let accessibilityLabel: String
  /// The pill's width at rest. Hidden is as wide as it is high, so the pill leaves as a drop.
  let width: CGFloat
  /// Outlives `scene.drop` while the drop flows back.
  let captures: [CaptureItem]
  let isNewDrop: Bool

  static let hidden = PillDrawing()

  private init() {
    scene = .hidden
    isInstant = false
    isPrewarmed = true
    content = nil
    accessibilityLabel = ""
    width = OverlayMetrics.pillHeight
    captures = []
    isNewDrop = false
  }

  /// `now` and `hostNow` convert the manual paste deadline from the dictation clock.
  init(
    _ frame: PillFrame, after previous: PillDrawing = .hidden, now: Date = .now, hostNow: HostTime = .now()
  ) {
    scene = frame.scene
    isInstant = frame.isInstant
    isPrewarmed = false
    captures = scene.drop?.captures ?? previous.captures
    isNewDrop = previous.scene.drop == nil && scene.drop != nil
    accessibilityLabel = scene.lead?.accessibilityLabel ?? ""
    content =
      switch scene.lead {
      case nil: previous.content?.leaving
      case .voice(.connecting) where scene.video == nil: .connecting
      case .voice(let voice): .voice(VoiceMark.Phase(voice, isWaitLong: scene.isWaitLong), scene.video)
      case .flash: .check
      case .notice(let notice): .notice(notice.alert(now: now, hostNow: hostNow))
      #if FEATURE_LEARN_FROM_EDITS
        case .offer(let offer): offer.step == .added ? .check : .offer(OfferLine(offer, in: .pill))
      #endif
      }
    width =
      if scene == .hidden {
        OverlayMetrics.pillHeight
      } else if scene.standsStill, previous.isShown {
        previous.width
      } else {
        content?.restingWidth ?? OverlayMetrics.pillHeight
      }
  }

  var isShown: Bool { scene != .hidden }

  var standsStill: Bool { scene.standsStill }

  /// The content has buttons of its own, so `PillControls` has none.
  var holdsButtons: Bool {
    #if FEATURE_LEARN_FROM_EDITS
      if case .offer = scene.lead, case .offer = content { return true }
    #endif
    return false
  }

  /// The content takes its place without an animation.
  var swapsAtOnce: Bool { isInstant || standsStill }

  var dropSize: CGSize {
    guard let drop = scene.drop, drop.isListOpen else {
      return CGSize(width: OverlayMetrics.pillHeight, height: OverlayMetrics.pillHeight)
    }
    return CaptureDropList.size(rows: drop.captures.count)
  }
}

extension PillContent {
  fileprivate var leaving: PillContent {
    switch self {
    // The wave goes on until it is out of sight.
    case .voice(.waiting, _): .voice(.waiting, nil)
    case .voice: .voice(.leaving, nil)
    #if FEATURE_LEARN_FROM_EDITS
      case .offer(let line): .offer(line.leaving)
    #endif
    default: self
    }
  }

  @MainActor fileprivate var restingWidth: CGFloat {
    switch self {
    case .voice(_, nil): OverlayMetrics.pillMark.width + 2 * OverlayMetrics.pillInset
    case .voice: OverlayMetrics.pillVideoWidth
    case .check: OverlayMetrics.pillHeight
    #if FEATURE_LEARN_FROM_EDITS
      case .offer(let line): line.width
    #endif
    case .connecting: PillCopyWidths.width(of: PillWord.connecting, saying: PillWord.connecting.text)
    case .notice(let alert):
      PillCopyWidths.width(of: PillNotice(alert: alert), saying: alert.accessibilityLabel)
    }
  }
}

/// The widths of the pill's fixed copy. The first measurement of each kind takes 3 to 6 ms on the
/// main actor, so the host takes them all before the first press.
@MainActor enum PillCopyWidths {
  private(set) static var measured: [String: CGFloat] = [:]

  static func prewarm() {
    let notices = [Notice.manualPaste(until: .now())] + DictationFailureReason.shown.map(Notice.failure)
    for content in [.connecting] + notices.map({ PillContent.notice($0.alert()) }) {
      _ = content.restingWidth
    }
  }

  fileprivate static func width(of content: some View, saying copy: String) -> CGFloat {
    if let width = measured[copy] { return width }
    let width =
      NSHostingView(rootView: content).fittingSize.width.rounded(.up) + 2 * OverlayMetrics.pillInset
    measured[copy] = width
    return width
  }
}
