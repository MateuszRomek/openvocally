#if DEBUG
  import DictationCore
  import Foundation
  import Overlay
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "overlay-demo")

  /// Launch with `-overlayDemo YES` to drive the real overlay through a scripted loop instead of
  /// the hotkeys. `-overlayDemoScenario paste` or
  /// `manualPaste` loops one dictation instead of every state, `pasteThenManualPaste`
  /// alternates the two, and `recording` keeps recording with the meter, to measure its CPU.
  /// `captures` keeps a dictation with captures and a video on screen for a pointer to try, and
  /// `capturesUnderOverlay` does it with the capture overlay up (`PillPlayground`).
  /// `offer` offers a corrected word to click (`OfferDemo`).
  /// The pipeline never starts, so nothing is recorded or pasted.
  @MainActor enum OverlayDemo {
    private enum Scenario: String {
      case all, paste, manualPaste, pasteThenManualPaste, recording
      case captures, capturesUnderOverlay, offer
    }

    private static var playground: PillPlayground?

    static var isRequested: Bool {
      UserDefaults.standard.bool(forKey: "overlayDemo")
    }

    private static var scenario: Scenario {
      UserDefaults.standard.string(forKey: "overlayDemoScenario").flatMap(Scenario.init) ?? .all
    }

    static func run(_ overlay: PillHost) async {
      let scenario = Self.scenario
      if scenario == .captures || scenario == .capturesUnderOverlay {
        let playground = PillPlayground(overlay)
        self.playground = playground
        await playground.run(underOverlay: scenario == .capturesUnderOverlay)
        return
      }
      if scenario == .offer {
        await OfferDemo(overlay)?.run()
        return
      }
      while !Task.isCancelled {
        switch scenario {
        case .all: await loopAll(overlay)
        case .paste: await loopPaste(overlay)
        case .manualPaste: await loopManualPaste(overlay)
        case .pasteThenManualPaste:
          await loopPaste(overlay)
          await loopManualPaste(overlay)
        case .recording:
          overlay.show(.recording(.toggle))
          await feedMeter(overlay, for: .seconds(60))
        case .captures, .capturesUnderOverlay, .offer: return
        }
      }
    }

    private static func loopPaste(_ overlay: PillHost) async {
      await recordWithMeter(overlay)
      await step("transcribing", .transcribing, for: .milliseconds(700), overlay)
      await step("pasting", .pasting, for: .milliseconds(200), overlay)
      await step("complete", .complete, for: .milliseconds(650), overlay)
      await step("hidden", .idle, for: .milliseconds(1500), overlay)
    }

    private static func loopManualPaste(_ overlay: PillHost) async {
      await recordWithMeter(overlay)
      await step("transcribing", .transcribing, for: .milliseconds(500), overlay)
      let window = DictationMachine.manualPasteWindow
      let until = HostTime.now().advanced(by: window)
      await step("manual paste", .awaitingManualPaste(until: until), for: window, overlay)
      await step("hidden", .idle, for: .milliseconds(1500), overlay)
    }

    private static func recordWithMeter(_ overlay: PillHost) async {
      await step("starting", .starting(.pushToTalk), for: .milliseconds(150), overlay)
      overlay.show(.recording(.pushToTalk))
      logger.info("recording with meter")
      await feedMeter(overlay, for: .milliseconds(2500))
    }

    private static func loopAll(_ overlay: PillHost) async {
      await recordWithMeter(overlay)
      await step("transcribing", .transcribing, for: .milliseconds(700), overlay)
      await step("pasting", .pasting, for: .milliseconds(200), overlay)
      await step("complete", .complete, for: .milliseconds(650), overlay)
      await step("hidden", .idle, for: .seconds(1), overlay)

      logger.info("connecting bluetooth mic")
      overlay.show(.starting(.pushToTalk))
      try? await Task.sleep(for: .milliseconds(1800))
      overlay.show(.recording(.pushToTalk))
      await feedMeter(overlay, for: .milliseconds(1500))
      await step("hidden", .idle, for: .seconds(1), overlay)

      await step("recording", .recording(.toggle), for: .seconds(1), overlay)
      await step("no speech", .failed(.noSpeech), for: .milliseconds(2900), overlay)
      await step("hidden", .idle, for: .seconds(1), overlay)

      await step("recording", .recording(.toggle), for: .seconds(1), overlay)
      await step("transcribing", .transcribing, for: .milliseconds(500), overlay)
      let until = HostTime.now().advanced(by: DictationMachine.manualPasteWindow)
      await step("manual paste", .awaitingManualPaste(until: until), for: .seconds(4), overlay)
      await step("manual paste expired", .failed(.manualPasteExpired), for: .milliseconds(2900), overlay)
      await step("hidden", .idle, for: .seconds(1), overlay)
    }

    private static func step(
      _ scene: String, _ phase: DictationPhase, for duration: Duration, _ overlay: PillHost
    ) async {
      logger.info("\(scene, privacy: .public)")
      overlay.show(phase)
      try? await Task.sleep(for: duration)
    }

    private static func feedMeter(_ overlay: PillHost, for duration: Duration) async {
      let start = ContinuousClock.now
      while ContinuousClock.now - start < duration, !Task.isCancelled {
        let t = (ContinuousClock.now - start) / .seconds(1)
        overlay.meter(loudness: Float(0.5 + 0.4 * sin(t * 5)))
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
  }
#endif
