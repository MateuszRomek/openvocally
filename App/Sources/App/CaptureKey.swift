#if FEATURE_CAPTURE
  import Dictation
  import Foundation
  import DictationCore
  import Hotkeys
  import Overlay
  import OverlayCore

  /// Connects the Capture key and the capture pill to the overlay. The key is armed by the
  /// hotkey matcher only during a toggle dictation with the switch on; the overlay and the pill
  /// go away as soon as that dictation leaves recording, whether it stopped, was canceled with
  /// Esc or failed.
  @MainActor final class CaptureKey {
    let overlay = CaptureOverlay()
    var pipeline: DictationPipeline?
    /// The captures folder, for the pill's thumbnail. nil without a capture store.
    var capturesFolder: URL?
    private lazy var cycle = CaptureCycle { [overlay] in Self.advance(overlay, pressedAt: $0) }
    private lazy var pill = CapturePillPanel(cycle: cycle)
    private var session: SessionID?

    init() {
      overlay.onDismiss = { Screenshotter.discard() }
      overlay.onSelect = { [weak self] selection in
        guard let self, let pipeline, let session else { return }
        Self.shoot(selection, overlay: overlay, into: pipeline, session: session)
      }
    }

    func run(_ hotkeys: Hotkeys, switch screenCapture: ScreenCapture) async {
      cycle.gate.enabled = screenCapture.enabled
      hotkeys.setCaptureEnabled(screenCapture.enabled)
      screenCapture.onEnabledChange = { [weak self] on in
        hotkeys.setCaptureEnabled(on)
        self?.cycle.gate.enabled = on
        if !on { self?.endCycle() }
      }
      for await pressedAt in hotkeys.captureKeys {
        cycle.press(at: pressedAt)
      }
    }

    func didUpdate(_ update: DictationUpdate) {
      session = update.session
      cycle.gate.phaseDidChange(to: update.phase)
      if !cycle.gate.admitsPress { endCycle() }
      capturesDidChange(CaptureTally(update.captures, in: capturesFolder))
    }

    /// What the dictation has captured so far, from the screenshot and video work.
    func capturesDidChange(_ tally: CaptureTally) {
      guard cycle.gate.admitsPress else { return }
      pill.update(tally)
    }

    func notchDidMove(to anchor: NotchAnchor?) {
      pill.follow(anchor)
    }

    private func endCycle() {
      overlay.dismiss()
      pill.update(.empty)
    }

    /// A Capture key press or a pill click. Opening the overlay queries the shareable content once for the
    /// session's picks, after the panels are up so the query sees them.
    static func advance(_ overlay: CaptureOverlay, pressedAt: HostTime) {
      let wasShown = !overlay.shownDisplays.isEmpty
      overlay.advance(pressedAt: pressedAt)
      if !wasShown, !overlay.shownDisplays.isEmpty { Screenshotter.prefetch() }
    }

    /// The pick whose still the overlay shows. An older pick that finishes later leaves it.
    private static var frozenPick: UInt64 = 0

    /// A Screenshot-mode pick: the still is taken and shown frozen in the overlay, then saved
    /// to the session. Video picks belong to the recorder.
    static func shoot(
      _ selection: CaptureSelection, overlay: CaptureOverlay, into pipeline: DictationPipeline,
      session: SessionID
    ) {
      guard selection.mode == .screenshot else { return }
      let excluded = overlay.windowNumbers
      pipeline.addScreenshot(to: session, selectedAt: .now()) { pick in
        let shot = try await Screenshotter.take(selection, excluding: excluded)
        await freeze(shot, of: pick, in: overlay)
        return try await Screenshotter.png(shot.image)
      }
    }

    private static func freeze(_ shot: Screenshotter.Shot, of pick: UInt64, in overlay: CaptureOverlay) {
      guard pick > frozenPick else { return }
      frozenPick = pick
      overlay.freeze(shot.image, in: shot.frame)
    }
  }
#endif
