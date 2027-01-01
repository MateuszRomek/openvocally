#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Foundation
  import Testing

  @testable import EditLearning

  /// Whose Accessibility is turned on, and when it goes back.
  @MainActor struct AppWakerTests {
    private func woken() async -> LearnerRig {
      let rig = await LearnerRig()
      rig.apps.makeChromium()
      rig.learner?.dictation(isActive: true)
      rig.learner?.dictation(isActive: false)
      await rig.settle()
      #expect(rig.apps.isEnhanced() == true)
      return rig
    }

    @Test func `stop puts a woken app back`() async {
      let rig = await woken()
      await rig.stop()
      #expect(rig.apps.enhancedSets() == [true, false])
    }

    @Test func `an app is put back 20 minutes after the last dictation into it`() async {
      let rig = await woken()
      await rig.wait(.seconds(19 * 60), step: .seconds(60))
      rig.learner?.dictation(isActive: true)
      rig.learner?.dictation(isActive: false)
      await rig.settle()
      await rig.wait(.seconds(19 * 60), step: .seconds(60))
      #expect(rig.apps.enhancedSets() == [true])
      await rig.wait(.seconds(60))
      await rig.eventually { rig.apps.enhancedSets() == [true, false] }
      #expect(rig.clock.sleepers == 0)
    }

    @Test func `a dictation into another app does not keep an app awake`() async {
      let rig = await woken()
      await rig.wait(.seconds(19 * 60), step: .seconds(60))
      rig.apps.bringToFront(FakeApps.mail)
      rig.learner?.dictation(isActive: true)
      await rig.settle()
      await rig.wait(.seconds(60))
      await rig.eventually { rig.apps.enhancedSets() == [true, false] }
    }

    @Test(arguments: [true, false])
    func `a later app with the same process id stays as it is`(byStop: Bool) async {
      let rig = await woken()
      let later = RunningApp(
        process: FakeApps.chat.process, bundleIdentifier: FakeApps.chat.bundleIdentifier, bundle: nil,
        launchDate: .now)
      rig.apps.run(later)
      if byStop { await rig.stop() } else { await rig.wait(.seconds(20 * 60), step: .seconds(60)) }
      #expect(rig.clock.sleepers == 0)
      #expect(rig.apps.enhancedSets() == [true])
    }

    @Test func `an app that was awake already stays as it is`() async {
      let rig = await LearnerRig()
      rig.apps.makeChromium(isOn: true)
      rig.apps.focus(nil)
      rig.learner?.dictation(isActive: true)
      await rig.settle()
      await rig.stop()
      #expect(rig.apps.appQuestions > 0)
      #expect(rig.apps.enhancedSets() == [])
    }

    @Test func `an app stays awake while VoiceOver runs`() async {
      let rig = await woken()
      rig.apps.setVoiceOver(true)
      await rig.stop()
      #expect(rig.apps.enhancedSets() == [true])
    }

    @Test(arguments: [true, false])
    func `an app that VoiceOver kept awake is put back later`(byStop: Bool) async {
      let rig = await woken()
      rig.apps.setVoiceOver(true)
      await rig.wait(.seconds(21 * 60), step: .seconds(60))
      #expect(rig.apps.enhancedSets() == [true])
      rig.apps.setVoiceOver(false)
      if byStop { await rig.stop() } else { await rig.wait(.seconds(20 * 60), step: .seconds(60)) }
      await rig.eventually { rig.apps.enhancedSets() == [true, false] }
    }

    @Test func `after stop a dictation wakes no app`() async {
      let rig = await LearnerRig()
      rig.apps.makeChromium()
      await rig.stop()
      rig.learner?.dictation(isActive: true)
      await rig.settle()
      #expect(rig.apps.enhancedSets() == [])
    }

    @Test func `only an app built on Chromium is woken`() async {
      let rig = await LearnerRig()
      rig.apps.focus(nil)
      rig.learner?.dictation(isActive: true)
      await rig.settle()
      #expect(rig.apps.appQuestions > 0)
      #expect(rig.apps.enhancedSets() == [])
    }

    @Test func `an app that does not answer is not woken`() async {
      let rig = await LearnerRig()
      rig.apps.makeChromium()
      rig.apps.failFocus(.busy)
      rig.learner?.dictation(isActive: true)
      await rig.settle()
      #expect(rig.apps.enhancedSets() == [])
    }
  }
#endif
