#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices
  import DictationCore
  import Foundation
  import Testing

  @testable import EditLearning

  /// From a paste to a saved word.
  @MainActor struct EditLearnerTests {
    @Test func `a fix is offered at its word, and Add saves it`() async throws {
      let rig = await LearnerRig.offering()
      let answer = try #require(rig.answer)
      answer(.add("Vercel"))
      await rig.eventually { rig.drawn.last == "check" }
      #expect(rig.vocabulary.words.map(\.term) == ["Vercel"])
      await rig.wait(.seconds(1))
      await rig.eventually { rig.drawn.last == "hide" }
    }

    @Test func `of several words fixed without a stop the last one is offered first`() async {
      let rig = await LearnerRig()
      var text = "wersel i strajp i githab i figmo"
      await rig.paste(text)
      for (heard, written) in [
        ("wersel", "Vercel"), ("strajp", "Stripe"), ("githab", "GitHub"), ("figmo", "Figma"),
      ] {
        text = text.replacing(heard, with: written)
        await rig.write(text, caretAfter: written)
      }
      await rig.wait(.seconds(1))
      await rig.eventually { !rig.drawn.isEmpty }
      await rig.wait(.seconds(21))
      let offers = [
        "figmo > Figma at 370", "wersel > Vercel at 100", "strajp > Stripe at 190", "githab > GitHub at 280",
      ]
      await rig.eventually { rig.drawn == offers.flatMap { [$0, "hide"] } }
    }

    @Test func `the words of the field are not kept in the dictionaries of the app`() async throws {
      let asked = AskedWords()
      let rig = await LearnerRig.offering(asking: asked)
      let answer = try #require(rig.answer)
      answer(.add("Vercel"))
      await rig.eventually { rig.drawn.last == "check" }
      #expect(asked.texts.allSatisfy { !$0.contains("wersel") && !$0.contains("Vercel") })
    }

    @Test func `a fix is offered when the field is emptied right after the last key`() async {
      let rig = await LearnerRig()
      await rig.paste()
      // Both run on the learner's thread, so a reading that came later would find the field empty.
      await rig.onThread { apps in
        apps.write(WatchRig.fixed, caretAfter: "Vercel")
        apps.write("")
      }
      await rig.eventually { rig.drawn == ["wersel > Vercel in the pill"] }
    }

    @Test func `an answer to an offer that is gone changes nothing`() async throws {
      let rig = await LearnerRig.offering()
      let answer = try #require(rig.answer)
      await rig.wait(.seconds(5))
      await rig.eventually { rig.drawn.last == "hide" }
      answer(.add("Vercel"))
      await rig.settle()
      await rig.wait(.seconds(1))
      #expect(rig.vocabulary.words.isEmpty)
      #expect(rig.drawn.last == "hide")
    }

    @Test func `the offer follows its word, and goes to the pill when the word is out of sight`() async {
      let rig = await LearnerRig.offering()
      rig.apps[1].origin.x = 130
      await rig.wait(EditLearner.follow)
      await rig.eventually { rig.drawn.last == "move to 270" }
      rig.apps[1].origin.y = 900
      await rig.wait(EditLearner.follow)
      await rig.eventually { rig.drawn.last == "wersel > Vercel in the pill" }
    }

    @Test func `an answer that comes too late does not move the offer`() async {
      let rig = await LearnerRig.offering()
      rig.apps[1].failure = .busy
      await rig.wait(.milliseconds(500))
      rig.apps[1].failure = nil
      await rig.wait(.milliseconds(500))
      #expect(rig.drawn.count == 1)
    }

    @Test func `an app that wakes up has a field a little later`() async {
      let rig = await LearnerRig()
      rig.apps.makeChromium()
      rig.apps.focus(nil)
      await rig.paste()
      await rig.wait(.seconds(2))
      #expect(rig.apps.textReads() == 0)
      rig.apps.focus(1)
      await rig.wait(EditLearner.openRetry)
      await rig.eventually { rig.apps.textReads() > 0 }
      await rig.write(LearnerRig.fixed, caretAfter: "Vercel")
      await rig.wait(.seconds(1))
      await rig.eventually { rig.drawn == ["wersel > Vercel at 240"] }
    }

    // MARK: What is never read

    nonisolated static let forbidden: [(String, FakeApps.Field)] = [
      ("a password", FakeApps.Field(subrole: kAXSecureTextFieldSubrole)),
      ("no text field", FakeApps.Field(takesText: false)),
      ("over the limit", FakeApps.Field(length: FieldText.longest + 1)),
      ("does not answer", FakeApps.Field(failure: .busy)),
      ("does not say what it is", FakeApps.Field(subroleFailure: .refused)),
    ]

    @Test(arguments: forbidden.indices)
    func `the text of a field that must not be read is never asked for`(index: Int) async {
      let rig = await LearnerRig()
      rig.apps[1] = Self.forbidden[index].1
      await rig.paste()
      await rig.write(LearnerRig.fixed, caretAfter: "Vercel")
      await rig.wait(.seconds(4))
      #expect(rig.apps.textReads() == 0)
      #expect(!rig.apps.questions.isEmpty)
      #expect(rig.apps.observers == 0)
      #expect(rig.drawn == [])
    }

    @Test func `nothing is read while macOS protects the keyboard for a password`() async {
      let rig = await LearnerRig()
      rig.apps.setSecureInput(true)
      await rig.paste()
      await rig.wait(.seconds(4))
      #expect(rig.apps.textReads() == 0)
    }

    @Test func `a field that turns into a password field is not read again`() async {
      let rig = await LearnerRig()
      await rig.paste()
      let reads = rig.apps.textReads()
      #expect(reads > 0)
      rig.apps[1].subrole = kAXSecureTextFieldSubrole
      await rig.write(LearnerRig.fixed, caretAfter: "Vercel")
      await rig.wait(.seconds(1))
      #expect(rig.apps.textReads() == reads)
      #expect(rig.apps.observers == 0)
    }

    @Test func `the place of a word is not asked for in what is a password field now`() async {
      let rig = await LearnerRig.offering()
      await rig.wait(EditLearner.follow)
      let reads = rig.apps.textReads()
      rig.apps[1].subrole = kAXSecureTextFieldSubrole
      await rig.wait(.seconds(1))
      #expect(rig.apps.textReads() == reads)
    }

    @Test(arguments: ["com.apple.Terminal", "com.microsoft.VSCode"])
    func `a terminal or an editor is neither woken nor read`(bundleIdentifier: String) async {
      let rig = await LearnerRig()
      let app = RunningApp(process: 900_003, bundleIdentifier: bundleIdentifier, bundle: nil)
      rig.apps.makeChromium(app)
      rig.apps.focus(1, in: app)
      rig.apps.bringToFront(app)
      await rig.paste(into: app)
      await rig.wait(.seconds(4))
      #expect(rig.apps.questions.isEmpty)
      #expect(rig.apps.appQuestions == 0)
      #expect(rig.apps.enhancedSets(app) == [])
    }

    @Test func `an app that the paste did not go to is not read`() async {
      let rig = await LearnerRig()
      rig.learner?.pasted(LearnerRig.pasted, into: TargetApp(name: nil, bundleIdentifier: "com.example.mail"))
      rig.learner?.pasted(LearnerRig.pasted, into: nil)
      await rig.settle()
      #expect(rig.apps.questions.isEmpty)
      #expect(rig.apps.appQuestions == 0)
    }

    @Test func `another field that takes the focus is not read`() async {
      let rig = await LearnerRig()
      await rig.paste()
      rig.apps[2] = FakeApps.Field(text: "a secret")
      rig.apps.focus(2)
      await rig.write("a secret plan", in: 2)
      await rig.wait(.seconds(2))
      #expect(rig.apps.textReads(of: 2) == 0)
      #expect(rig.apps.observedFields.contains(1))
      #expect(!rig.apps.observedFields.contains(2))
    }

    /// Asks the learner to watch a paste that did not get to field 1, and gives field 2 the same text.
    private func pasteNowhere(_ rig: LearnerRig) async {
      rig.apps[2] = FakeApps.Field(text: LearnerRig.pasted)
      rig.learner?.pasted(
        LearnerRig.pasted, into: TargetApp(name: nil, bundleIdentifier: FakeApps.chat.bundleIdentifier))
      await rig.settle()
    }

    private func expectOnlyField1(_ rig: LearnerRig) async {
      rig.apps.focus(2)
      await rig.wait(.seconds(4))
      #expect(rig.apps.textReads(of: 2) == 0)
      #expect(rig.apps.observers == 0)
      #expect(rig.drawn == [])
    }

    @Test func `a field without the paste is left as soon as the focus is`() async {
      let rig = await LearnerRig()
      rig.apps[1].text = "I go tomorrow"
      await pasteNowhere(rig)
      #expect(rig.apps.observedFields == [1])
      rig.apps.focus(2)
      await rig.settle()
      #expect(rig.apps.observers == 0)
      await expectOnlyField1(rig)
    }

    @Test func `no other field is taken for one that answers late`() async {
      let rig = await LearnerRig()
      rig.apps[1].failure = .busy
      await pasteNowhere(rig)
      await expectOnlyField1(rig)
    }

    /// Safari names no field at the first question either.
    @Test(arguments: [true, false])
    func `of an app that wakes up only the first field is read`(isBuiltOnChromium: Bool) async {
      let rig = await LearnerRig()
      if isBuiltOnChromium { rig.apps.makeChromium() }
      rig.apps.focus(nil)
      rig.learner?.dictation(isActive: true)
      await pasteNowhere(rig)
      #expect(rig.apps.observers > 0)
      rig.apps[1].text = "a secret"
      rig.apps.focus(1)
      await rig.wait(EditLearner.openRetry)
      #expect(rig.apps.textReads() == 1)
      await expectOnlyField1(rig)
    }

    // MARK: A field that dies

    private func replace(_ rig: LearnerRig, by field: Int, holding text: String) async {
      await rig.onThread { apps in
        for id in 1..<field { apps[id].failure = .gone }
        apps[field] = FakeApps.Field(text: text)
        apps.focus(field)
        apps.tell(.destroyed, of: field - 1)
      }
    }

    @Test func `a dead field is replaced once by the field with the same text`() async {
      let rig = await LearnerRig()
      await rig.paste()
      await replace(rig, by: 2, holding: LearnerRig.pasted)
      await rig.write(LearnerRig.fixed, caretAfter: "Vercel", in: 2)
      await rig.wait(.seconds(1))
      await rig.eventually { rig.drawn == ["wersel > Vercel at 240"] }
      await replace(rig, by: 3, holding: LearnerRig.fixed)
      #expect(rig.apps.textReads(of: 3) == 0)
      #expect(rig.apps.observedFields == [])
    }

    @Test func `a field with another text does not take the place of a dead one`() async {
      let rig = await LearnerRig()
      await rig.paste()
      await replace(rig, by: 2, holding: "Notes about something else entirely")
      let reads = rig.apps.textReads(of: 2)
      await rig.write("Notes about something else", in: 2)
      await rig.wait(.seconds(2))
      #expect(reads == 1)
      #expect(rig.apps.textReads(of: 2) == reads)
      #expect(rig.apps.observers == 0)
    }

    // MARK: What stays behind

    @discardableResult private func expectNothingLeft(
      _ rig: LearnerRig, sourceLocation: SourceLocation = #_sourceLocation
    ) async -> Bool {
      let hasNoObserver = await rig.eventually(
        { rig.apps.observers == 0 }, "an observer is left", sourceLocation: sourceLocation)
      guard hasNoObserver else { return false }
      return await rig.eventually(
        { rig.clock.sleepers == 0 }, "a timer is left", sourceLocation: sourceLocation)
    }

    @Test func `after 2 minutes no observer and no timer is left`() async {
      let rig = await LearnerRig()
      await rig.paste()
      #expect(rig.apps.observers > 0)
      #expect(rig.clock.sleepers > 0)
      await rig.wait(.seconds(119), step: .seconds(1))
      #expect(rig.apps.observers > 0)
      await rig.wait(.seconds(1))
      await expectNothingLeft(rig)
    }

    @Test func `a Mac that slept past every deadline leaves nothing behind`() async {
      let rig = await LearnerRig.offering()
      await rig.wait(.seconds(8 * 3600), step: .seconds(8 * 3600))
      await rig.eventually { rig.drawn.last == "hide" }
      await rig.wait(.seconds(120), step: .seconds(120))
      await expectNothingLeft(rig)
    }

    @Test func `another app in front ends the watch, and OpenVocally itself does not`() async {
      let rig = await LearnerRig.offering()
      rig.apps.bringToFront(RunningApp(process: getpid(), bundleIdentifier: nil, bundle: nil))
      rig.apps.bringToFront(FakeApps.chat)
      await rig.settle()
      // An offer that ended would not move.
      rig.apps[1].origin.x = 130
      await rig.wait(EditLearner.follow)
      await rig.eventually { rig.drawn == ["wersel > Vercel at 240", "move to 270"] }
      rig.apps.bringToFront(FakeApps.mail)
      await rig.eventually { rig.drawn.last == "hide" }
      await expectNothingLeft(rig)
      rig.apps.bringToFront(FakeApps.chat)
      let reads = rig.apps.textReads()
      await rig.write(LearnerRig.pasted)
      await rig.settle()
      #expect(rig.apps.textReads() == reads)
    }

    @Test func `an app that quits while it is watched leaves nothing behind`() async {
      let rig = await LearnerRig.offering()
      rig.apps.quit()
      await rig.eventually { rig.drawn.last == "hide" }
      await expectNothingLeft(rig)
    }

    @Test func `a field that answers late is read again`() async {
      let rig = await LearnerRig()
      await rig.paste()
      rig.apps[1].failure = .busy
      await rig.write(LearnerRig.fixed, caretAfter: "Vercel")
      await rig.settle()
      rig.apps[1].failure = nil
      await rig.wait(.seconds(2))
      await rig.eventually { rig.drawn.first == "wersel > Vercel at 240" }
    }

    @Test func `an app that hangs is given up`() async {
      let rig = await LearnerRig()
      await rig.paste()
      rig.apps[1].failure = .busy
      await rig.write(LearnerRig.fixed)
      await rig.wait(.seconds(2))
      await expectNothingLeft(rig)
      let questions = rig.apps.questions.count
      await rig.wait(.seconds(2))
      #expect(rig.apps.questions.count == questions)
    }

    @Test(arguments: ["before a paste", "opening", "watching", "offering"])
    func `after stop nothing is left and nothing is read`(state: String) async {
      let rig = state == "offering" ? await LearnerRig.offering() : await LearnerRig()
      if state == "opening" { rig.apps.focus(nil) }
      if state == "opening" || state == "watching" { await rig.paste() }
      weak let learner = rig.learner
      await rig.stop()
      await expectNothingLeft(rig)
      await rig.eventually { rig.drawn.last == "the end" }
      #expect(rig.drawn.dropLast().last == (state == "offering" ? "hide" : nil))
      let questions = rig.apps.questions.count
      await rig.paste()
      await rig.stop()
      #expect(rig.apps.questions.count == questions)
      rig.release()
      await rig.eventually({ learner == nil }, "something still holds the learner")
    }

    @Test func `stop waits for the word just added, also behind an app that hangs`() async throws {
      let rig = await LearnerRig.offering(asking: AskedWords(delay: .milliseconds(50)))
      let answer = try #require(rig.answer)
      let hang = Task { await rig.onThread { _ in Thread.sleep(forTimeInterval: 0.3) } }
      try await Task.sleep(for: .milliseconds(50))
      answer(.add("Vercel"))
      await rig.stop()
      #expect(rig.vocabulary.words.map(\.term) == ["Vercel"])
      await hang.value
    }

    @Test(arguments: ["watching", "offering", "holding the offer"])
    func `a learner dropped without stop leaves nothing behind`(state: String) async throws {
      let rig = await LearnerRig.offering(inChromium: true)
      if state == "watching" { await rig.write(LearnerRig.pasted) }
      if state == "holding the offer" {
        let answer = try #require(rig.answer)
        answer(.hover(true))
        await rig.settle()
      }
      weak let learner = rig.learner
      rig.release()
      await rig.eventually({ learner == nil }, "something still holds the learner")
      await expectNothingLeft(rig)
      await rig.eventually { rig.apps.enhancedSets() == [true, false] }
      await rig.eventually({ rig.drawn.last == "the end" }, "the changes never end")
    }

    /// Half of the learners are stopped and half are dropped, while three threads call them. It ends with the
    /// first learner that fails, because each failure waits 10 s.
    @Test(.timeLimit(.minutes(5)))
    func `calls from several threads at the end leave nothing behind, and an added word is saved`()
      async throws
    {
      for round in 0..<240 {
        let rig = await LearnerRig.offering(inChromium: true)
        let answer = try #require(rig.answer)
        answer(.add("Vercel"))
        weak let weakLearner = rig.learner
        do {
          let learner = try #require(rig.learner)
          let calls = (0..<3).map { caller in
            Task.detached {
              for call in 0..<20 {
                learner.dictation(isActive: true)
                learner.pasted(
                  WatchRig.pasted, into: TargetApp(name: nil, bundleIdentifier: "com.example.chat"))
                learner.dictation(isActive: false)
                if call == 5 + caller, round.isMultiple(of: 2) { await learner.stop() }
              }
            }
          }
          for call in calls { await call.value }
          if round.isMultiple(of: 2) {
            await rig.settle()
            guard await expectNothingLeft(rig) else { return }
            try #require(rig.apps.enhancedSets() == [true, false])
          }
        }
        rig.release()
        guard await rig.eventually({ weakLearner == nil }, "something still holds the learner"),
          await expectNothingLeft(rig),
          await rig.eventually({ rig.apps.enhancedSets() == [true, false] }),
          await rig.eventually({ rig.vocabulary.words.map(\.term) == ["Vercel"] })
        else { return }
      }
    }

    @Test func `the thread ends after the work that was asked for before, also when it just began`() async {
      for _ in 0..<50 {
        weak var thread: FieldThread?
        await withCheckedContinuation { done in
          let held = FieldThread()
          thread = held
          held.perform { done.resume() }
          held.end()
        }
        // The running thread holds it.
        let end = ContinuousClock.now.advanced(by: .seconds(10))
        while thread != nil, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(thread == nil)
      }
    }
  }
#endif
