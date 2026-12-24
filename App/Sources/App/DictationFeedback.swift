import AppKit
import AudioCapture
import Dictation
import DictationCore
import Foundation
import Observation
import Overlay

/// What the user sees of a dictation outside the window: the pill, the phase the menus title
/// themselves by and the LB-01 feedback mark. `PillCore` decides what the pill
/// shows, but it never hears of a one-key hold before that is confirmed.
@MainActor @Observable final class DictationFeedback {
  private(set) var phase = DictationPhase.idle

  @ObservationIgnored private(set) var pill: PillHost?
  @ObservationIgnored private var shownSession: SessionID?

  /// Launch. The pill is made here rather than at init, because the model is built before the
  /// app finishes launching.
  func prepare() {
    #if DEBUG
      // `-pillReduceMotion YES` or `NO` forces the pill's Reduce Motion variant.
      let defaults = UserDefaults.standard
      let reduceMotion =
        defaults.object(forKey: "pillReduceMotion") == nil ? nil : defaults.bool(forKey: "pillReduceMotion")
      let separateSpaces =
        defaults.object(forKey: "pillSeparateSpaces") == nil
        ? nil : defaults.bool(forKey: "pillSeparateSpaces")
      // `-pillAppearance aqua`, `darkAqua`, `highContrastAqua` or `highContrastDarkAqua` forces
      // the panels' appearance.
      let appearance: NSAppearance.Name? =
        switch defaults.string(forKey: "pillAppearance") {
        case "aqua": .aqua
        case "darkAqua": .darkAqua
        case "highContrastAqua": .accessibilityHighContrastAqua
        case "highContrastDarkAqua": .accessibilityHighContrastDarkAqua
        default: nil
        }
      let pill =
        OverlayProbe.isRequested
        ? PillHost(
          pointer: { OverlayProbe.pointer }, reduceMotion: reduceMotion, appearance: appearance,
          separateSpaces: separateSpaces)
        : PillHost(reduceMotion: reduceMotion, appearance: appearance, separateSpaces: separateSpaces)
    #else
      let pill = PillHost()
    #endif
    pill.prewarm()
    self.pill = pill
  }

  func meter(_ levels: AudioLevels) {
    pill?.meter(loudness: levels.loudness)
  }

  /// One pipeline update that the Try it card did not take.
  func show(_ update: DictationUpdate) {
    // A one-key hold shows nothing until confirmed, so a ⌘ shortcut never flashes,
    // not even in the menu titles.
    if update.hold?.isConfirmed == false { return }
    phase = update.phase
    pill?.show(update.phase)
    if let pressedAt = update.pressedAt, update.session != shownSession, update.phase.showsRecording {
      shownSession = update.session
      Latency.feedbackShown(pressedAt: pressedAt, trigger: update.hold == nil ? .press : .hold)
    }
  }

  #if DEBUG
    /// Drives the pill through a scripted loop instead of the pipeline.
    func runDemo() async {
      guard let pill else { return }
      await OverlayDemo.run(pill)
    }

    func runProbe() async {
      guard let pill else { return }
      await OverlayProbe.run(pill)
    }
  #endif
}
