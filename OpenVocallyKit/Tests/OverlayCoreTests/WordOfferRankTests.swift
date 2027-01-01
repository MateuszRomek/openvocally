#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import OverlayCore
  import Testing

  struct WordOfferRankTests {
    static let offer = WordOffer(heard: "wersel", word: "Vercel")

    static func offering() -> PillRig {
      var rig = PillRig()
      rig.send(.offer(offer))
      return rig
    }

    @Test(
      arguments: [
        (.starting(.pushToTalk), .voice(.starting)), (.recording(.toggle), .voice(.recording)),
      ] as [(DictationPhase, PillLead)])
    func `a dictation takes the offer's place in one frame, without a swap`(
      phase: DictationPhase, lead: PillLead
    ) {
      var rig = Self.offering()
      #expect(rig.scene.lead == .offer(Self.offer))
      let before = rig.frames.count
      rig.send(.dictation(phase))
      #expect(rig.scene.lead == lead)
      #expect(rig.frames.count == before + 1)
      #expect(rig.frames.last?.isInstant == true)
    }

    @Test(
      arguments: [
        (.transcribing, .voice(.transcribing)), (.failed(.noSpeech), .notice(.failure(.noSpeech))),
        (.complete, .flash(.pasted)),
      ] as [(DictationPhase, PillLead)])
    func `an offer waits under everything else and shows once the pill is free`(
      phase: DictationPhase, lead: PillLead
    ) {
      var rig = PillRig()
      rig.send(.dictation(phase))
      rig.send(.offer(Self.offer))
      #expect(rig.scene.lead == lead)
      rig.send(.dictation(.idle))
      #expect(rig.scene.lead == .offer(Self.offer))
      rig.send(.offer(nil))
      #expect(rig.scene == .hidden)
    }

    @Test func `an offer can be pressed until it is added`() {
      var rig = Self.offering()
      #expect(rig.scene.takesPointer)
      var added = Self.offer
      added.step = .added
      rig.send(.offer(added))
      #expect(!rig.scene.takesPointer)
    }
  }
#endif
