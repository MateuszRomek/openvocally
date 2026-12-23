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
  /// The pipeline never starts, so nothing is recorded or pasted.
  @MainActor enum OverlayDemo {
    private enum Scenario: String {
      case all, paste, manualPaste, pasteThenManualPaste, recording
    }

    static var isRequested: Bool {
      UserDefaults.standard.bool(forKey: "overlayDemo")
    }

    private static var scenario: Scenario {
      UserDefaults.standard.string(forKey: "overlayDemoScenario").flatMap(Scenario.init) ?? .all
    }

    static func run(_ overlay: NotchHost) async {
      let scenario = Self.scenario
      while !Task.isCancelled {
        switch scenario {
        case .all: await loopAll(overlay)
        case .paste: await loopPaste(overlay)
        case .manualPaste: await loopManualPaste(overlay)
        case .pasteThenManualPaste:
          await loopPaste(overlay)
          await loopManualPaste(overlay)
        case .recording:
          show(.recording(.toggle), on: overlay)
          await feedMeter(overlay, for: .seconds(60))
        }
      }
    }

    private static func loopPaste(_ overlay: NotchHost) async {
      await recordWithMeter(overlay)
      await step("transcribing", .transcribing, for: .milliseconds(700), overlay)
      await step("pasting", .pasting, for: .milliseconds(200), overlay)
      await step("complete", .complete, for: .milliseconds(650), overlay)
      await step("hidden", .idle, for: .milliseconds(1500), overlay)
    }

    private static func loopManualPaste(_ overlay: NotchHost) async {
      await recordWithMeter(overlay)
      await step("transcribing", .transcribing, for: .milliseconds(500), overlay)
      let window = DictationMachine.manualPasteWindow
      let until = HostTime.now().advanced(by: window)
      await step("manual paste", .awaitingManualPaste(until: until), for: window, overlay)
      await step("hidden", .idle, for: .milliseconds(1500), overlay)
    }

    private static func recordWithMeter(_ overlay: NotchHost) async {
      await step("starting", .starting(.pushToTalk), for: .milliseconds(150), overlay)
      show(.recording(.pushToTalk), on: overlay)
      logger.info("recording with meter")
      await feedMeter(overlay, for: .milliseconds(2500))
    }

    private static func loopAll(_ overlay: NotchHost) async {
      await recordWithMeter(overlay)
      await step("transcribing", .transcribing, for: .milliseconds(700), overlay)
      await step("pasting", .pasting, for: .milliseconds(200), overlay)
      await step("complete", .complete, for: .milliseconds(650), overlay)
      await step("hidden", .idle, for: .seconds(1), overlay)

      logger.info("connecting bluetooth mic")
      show(.starting(.pushToTalk), on: overlay)
      try? await Task.sleep(for: .milliseconds(1800))
      show(.recording(.pushToTalk), on: overlay)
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
      _ scene: String, _ phase: DictationPhase, for duration: Duration, _ overlay: NotchHost
    ) async {
      logger.info("\(scene, privacy: .public)")
      show(phase, on: overlay)
      try? await Task.sleep(for: duration)
    }

    /// A waking microphone needs no call of its own: the core shows Connecting
    /// once the start outlasts the delay.
    static func show(_ phase: DictationPhase, on overlay: NotchHost) {
      overlay.show(phase)
    }

    private static func feedMeter(_ overlay: NotchHost, for duration: Duration) async {
      let start = ContinuousClock.now
      while ContinuousClock.now - start < duration, !Task.isCancelled {
        let t = (ContinuousClock.now - start) / .seconds(1)
        let loudness = 0.5 + 0.4 * sin(t * 5)
        let bands = (0..<20).map { band in
          let centre = 1 - abs(Double(band) - 9.5) / 10
          return Float(max(0, min(1, loudness * centre + 0.15 * sin(t * 17 + Double(band)))))
        }
        overlay.meter(bands: bands, level: bands.max() ?? 0)
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
  }
#endif
