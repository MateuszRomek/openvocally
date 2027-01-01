#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Testing

  @testable import EditLearning

  /// The switch in Settings and Accessibility, from a dictation in a chat to what is left afterwards.
  @MainActor struct LearnerSwitchTests {
    private let rig: LearnerRig
    private let learning: LearnerSwitch

    init() async {
      let rig = await LearnerRig(learns: false)
      rig.apps.makeChromium()
      self.rig = rig
      learning = LearnerSwitch(learner: { rig.makeLearner() }, screen: { { rig.draw($0) } })
    }

    private func dictate(_ text: String = LearnerRig.pasted) async {
      learning.dictation(.recording(.pushToTalk))
      learning.dictation(.transcribing)
      rig.apps.write(text)
      learning.pasted(text, into: TargetApp(name: nil, bundleIdentifier: FakeApps.chat.bundleIdentifier))
      learning.dictation(.complete)
      learning.dictation(.idle)
      await rig.settle()
    }

    private func fix() async {
      await rig.write(LearnerRig.fixed, caretAfter: "Vercel")
      await rig.wait(.seconds(1))
    }

    private func expectOffer(sourceLocation: SourceLocation = #_sourceLocation) async {
      await rig.eventually(
        { rig.drawn.last == "wersel > Vercel at 240" }, "no offer", sourceLocation: sourceLocation)
    }

    private func expectNothingLeft(sourceLocation: SourceLocation = #_sourceLocation) async {
      weak let learner = rig.learner
      rig.release()
      await rig.eventually({ learner == nil }, "a learner is left", sourceLocation: sourceLocation)
      #expect(rig.apps.observers == 0, sourceLocation: sourceLocation)
      #expect(rig.apps.isEnhanced() == false, "an app is left awake", sourceLocation: sourceLocation)
      await rig.eventually({ rig.clock.sleepers == 0 }, "a timer is left", sourceLocation: sourceLocation)
    }

    @Test(arguments: [(false, true), (true, false), (false, false)])
    func `switched off or without Accessibility no app is asked anything`(isOn: Bool, isAllowed: Bool) async {
      learning.isOn = isOn
      learning.isAllowed = isAllowed
      #expect(rig.learner == nil)
      await dictate()
      await fix()
      #expect(rig.apps.questions.isEmpty && rig.apps.appQuestions == 0)
      #expect(rig.drawn == [])
    }

    @Test(arguments: ["switched on", "allowed"])
    func `it works from then on, without a restart`(last: String) async throws {
      learning.isOn = last == "allowed"
      learning.isAllowed = last == "switched on"
      await dictate()
      learning.isOn = true
      learning.isAllowed = true
      await dictate()
      await fix()
      await expectOffer()
      let answer = try #require(rig.answer)
      answer(.add("Vercel"))
      await rig.eventually { rig.vocabulary.words.map(\.term) == ["Vercel"] }
    }

    @Test(arguments: ["switched off", "not allowed any more", "the app quits"])
    func `an offer that shows goes at once, and a late click saves nothing`(why: String) async throws {
      learning.isOn = true
      learning.isAllowed = true
      await dictate()
      await fix()
      await expectOffer()
      let answer = try #require(rig.answer)
      switch why {
      case "switched off": learning.isOn = false
      case "not allowed any more": learning.isAllowed = false
      default: await learning.stop()
      }
      #expect(rig.drawn.last == "hide at once")
      await learning.stop()
      let (drawn, questions) = (rig.drawn, rig.apps.questions.count)
      answer(.add("Vercel"))
      await dictate()
      await fix()
      await expectNothingLeft()
      #expect(rig.drawn == drawn)
      #expect(rig.apps.questions.count == questions)
      #expect(rig.vocabulary.words.isEmpty)
    }

    @Test func `switched off and on again it offers the word again`() async {
      learning.isOn = true
      learning.isAllowed = true
      for _ in 0..<2 {
        await dictate()
        await fix()
        await expectOffer()
        learning.isOn = false
        learning.isOn = true
      }
      await learning.stop()
      await expectNothingLeft()
    }

    @Test func `the offer hides for the whole next dictation and comes back after it`() async {
      learning.isOn = true
      learning.isAllowed = true
      await dictate()
      await fix()
      await expectOffer()
      learning.dictation(.starting(.pushToTalk))
      await rig.eventually { rig.drawn.last == "hide" }
      for phase in [DictationPhase.recording(.pushToTalk), .transcribing, .pasting, .failed(.noSpeech)] {
        learning.dictation(phase)
        await rig.wait(.seconds(3))
      }
      #expect(rig.drawn.last == "hide")
      learning.dictation(.idle)
      await expectOffer()
    }
  }
#endif
