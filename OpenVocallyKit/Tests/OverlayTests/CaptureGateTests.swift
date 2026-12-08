#if FEATURE_CAPTURE
  import DictationCore
  import Testing

  @testable import Overlay

  struct CaptureGateTests {
    private func gate(_ phases: [DictationPhase], enabled: Bool = true) -> CaptureGate {
      var gate = CaptureGate(enabled: enabled)
      for phase in phases { gate.phaseDidChange(to: phase) }
      return gate
    }

    @Test(arguments: [DictationPhase.starting(.toggle), .recording(.toggle)])
    func admitsDuringToggleDictation(phase: DictationPhase) {
      #expect(gate([phase]).admitsPress)
    }

    @Test(arguments: [DictationPhase.idle, .stopping, .complete, .recording(.pushToTalk)])
    func dropsAPressQueuedBeforeTheDictationLeftRecording(phase: DictationPhase) {
      #expect(!gate([.recording(.toggle), phase]).admitsPress)
    }

    @Test func dropsAPressQueuedBeforeTheSwitchWentOff() {
      var gate = gate([.recording(.toggle)])
      gate.enabled = false
      #expect(!gate.admitsPress)
    }
  }
#endif
