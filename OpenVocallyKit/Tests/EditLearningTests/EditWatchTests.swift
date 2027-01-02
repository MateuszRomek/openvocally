#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Foundation
  import Testing

  @testable import EditLearning

  /// When a fix counts as finished.
  struct EditWatchFixTests {
    private let fixed = WatchRig.fixed

    @Test func `a fix is judged 1 s after the last key`() throws {
      var rig = try WatchRig.watching()
      try rig.read("Wdrażam to na V jutro", caretAfter: "V")
      rig.wait(.milliseconds(900))
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.milliseconds(999))
      #expect(rig.take() == [])
      rig.wait(.milliseconds(1))
      let judgement = try #require(rig.judgement)
      #expect(judgement.pasted.string == WatchRig.pasted)
      #expect(judgement.pasted.string[judgement.paste] == WatchRig.pasted)
      #expect(rig.take() == ["judge \(fixed)"])
      rig.wait(.seconds(50))
      #expect(rig.take() == [])
    }

    @Test func `a fix is judged at once when the caret leaves the word`() throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Ver")
      try rig.read(fixed, caretAfter: "Vercel")
      #expect(rig.take() == [])
      try rig.read(fixed, caretAfter: "jutro")
      #expect(rig.take() == ["judge \(fixed)"])
    }

    @Test(arguments: ["", " \n", "Message ChatGPT"])
    func `a send 40 ms after the last key judges the text before it`(rest: String) throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.milliseconds(40))
      try rig.read(rest)
      #expect(rig.take() == ["judge \(fixed)"])
    }

    @Test(arguments: [WatchRig.pasted, "wersel"])
    func `what the app writes in the empty field after a send is not typing`(pasted: String) throws {
      var rig = try WatchRig.watching(pasted)
      try rig.read(pasted.replacing("wersel", with: "Vercel"), caretAfter: "Vercel")
      try rig.read("", caret: 0)
      try rig.judge("wersel > Vercel")
      _ = rig.take()
      try rig.read("Message ChatGPT", caret: 0)
      #expect(rig.take() == [])
      try rig.read("M", caretAfter: "M")
      #expect(rig.take().first == "hide at once")
    }

    @Test func `a name that is cleared shows the placeholder, and can still be written again`() throws {
      var rig = try WatchRig.watching("wersel")
      try rig.read("Message ChatGPT", caret: 0)
      rig.wait(.seconds(5))
      #expect(rig.take() == [])
      try rig.read("Vercel", caretAfter: "Vercel")
      rig.wait(.seconds(1))
      #expect(rig.take() == ["judge Vercel"])
    }

    @Test func `the offer of a message sent 40 ms after the last key shows in the pill`() throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.milliseconds(40))
      try rig.read("")
      try rig.judge("wersel > Vercel")
      #expect(rig.take() == ["judge \(fixed)", "show wersel > Vercel in the pill"])
      rig.wait(.seconds(5))
      #expect(rig.take() == ["hide", "close"])
    }

    @Test func `leaving the field judges a pending fix, and nothing when there is none`() throws {
      var rig = try WatchRig.watching()
      let field = try #require(rig.field)
      rig.send(.focusLeft(field))
      #expect(rig.take() == [])
      try rig.read(fixed, caretAfter: "Vercel")
      rig.send(.focusLeft(field))
      #expect(rig.take() == ["judge \(fixed)"])
    }

    @Test func `a field that is gone counts as sent`() throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Vercel")
      rig.send(.lost(try #require(rig.field)))
      try rig.judge("wersel > Vercel")
      #expect(rig.take() == ["judge \(fixed)", "show wersel > Vercel in the pill"])
    }

    @Test func `the next message is not a fix of the one before`() throws {
      var rig = try WatchRig.watching()
      try rig.read("")
      #expect(rig.take() == ["close"])
      try rig.read("Vercel")
      rig.wait(.seconds(200))
      #expect(rig.take() == [])
    }

    /// The readings after the paste of a name that is alone in its field.
    @Test(arguments: [
      ("wersel", ["werse", "w", "", "V", "Verc", "Vercel"]), ("wersel", ["", "V", "Vercel"]),
      ("open vokali", ["O", "OpenVoc", "OpenVocally"]), ("open vokali", ["OpenVocally"]),
      ("open vokali", ["", "OpenVocally"]), ("klod kod", ["C", "Claude", "Claude C", "Claude Code"]),
    ])
    func `a name alone in its field can be cleared and written again`(
      pasted: String, readings: [String]
    ) throws {
      var rig = try WatchRig.watching(pasted)
      for reading in readings {
        try rig.read(reading, caretAfter: reading.isEmpty ? nil : reading)
        rig.wait(.milliseconds(100))
      }
      _ = rig.take()
      rig.wait(.milliseconds(900))
      let fixed = try #require(readings.last)
      #expect(rig.take() == ["judge \(fixed)"])
      try rig.judge("\(pasted) > \(fixed)")
      #expect(rig.take() == ["show \(pasted) > \(fixed) at the word"])
    }

    @Test func `a short fix that is sent is offered when the app fills its empty field`() throws {
      var rig = try WatchRig.watching("open vokali")
      try rig.read("Open Vocally", caretAfter: "Vocally")
      rig.wait(.milliseconds(40))
      try rig.read("Message ChatGPT")
      try rig.judge("open vokali > Open Vocally")
      rig.wait(.seconds(2))
      #expect(rig.take().first == "judge Open Vocally")
      #expect(rig.offer?.word.term == "Open Vocally")
    }

    @Test func `a longer next message ends the watch of a short one`() throws {
      var rig = try WatchRig.watching("wersel")
      try rig.read("")
      try rig.read("Jutro")
      #expect(rig.take() == [])
      try rig.read("Jutro wrzucam to na Vercel")
      #expect(rig.take() == ["close"])
    }

    @Test func `typing after the paste is no fix`() throws {
      var rig = try WatchRig.watching()
      try rig.read(WatchRig.pasted + " rano", caretAfter: "rano")
      rig.wait(.seconds(10))
      try rig.read("")
      #expect(rig.take() == ["close"])
    }

    @Test func `a paste of one word can be typed over`() throws {
      var rig = try WatchRig.watching("wersel")
      try rig.read("V", caretAfter: "V")
      try rig.read("Vercel", caretAfter: "Vercel")
      rig.wait(.seconds(1))
      #expect(rig.take() == ["judge Vercel"])
    }

    @Test func `a judgement that comes back after more typing changes nothing`() throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.seconds(1))
      let late = try rig.judged(["wersel > Vercel"])
      try rig.read(fixed + " rano", caretAfter: "rano")
      _ = rig.take()
      rig.send(late)
      #expect(rig.take() == [])
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel")
      #expect(rig.take() == ["judge \(fixed) rano", "show wersel > Vercel at the word"])
    }

    // MARK: The starting point

    @Test func `the pasted text may appear 3 s late`() throws {
      var rig = WatchRig()
      rig.send(.pasted(WatchRig.pasted, into: FakeApps.chat))
      try rig.read("")
      rig.wait(.milliseconds(2_900))
      try rig.read("Hej, " + WatchRig.pasted)
      try rig.read("Hej, " + fixed, caretAfter: "Vercel")
      rig.wait(.seconds(1))
      let judgement = try #require(rig.judgement)
      #expect(judgement.pasted.string[judgement.paste] == WatchRig.pasted)
      #expect(rig.take() == ["open", "judge Hej, \(fixed)"])
    }

    @Test func `a field without the pasted text is left after 3 s`() throws {
      var rig = WatchRig()
      rig.send(.pasted(WatchRig.pasted, into: FakeApps.chat))
      try rig.read(fixed)
      rig.wait(.milliseconds(2_999))
      #expect(rig.take() == ["open"])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["close"])
      try rig.read(WatchRig.pasted)
      try rig.read(fixed)
      rig.wait(.seconds(10))
      #expect(rig.take() == [])
    }

    @Test(arguments: [WatchRig.pasted, "wersel"])
    func `text of the person's own does not keep the watch past 2 minutes`(pasted: String) throws {
      var rig = WatchRig()
      rig.send(.pasted(pasted, into: FakeApps.chat))
      rig.wait(.seconds(2))
      try rig.read(pasted)
      var text = pasted
      for _ in 0..<119 {
        rig.wait(.seconds(1))
        text += " a"
        try rig.read(text)
      }
      rig.wait(.milliseconds(999))
      #expect(rig.take() == ["open"])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["close"])
    }

    @Test func `a cleared field is left 2 minutes after the text was found`() throws {
      var rig = try WatchRig.watching("wersel")
      rig.wait(.seconds(110))
      try rig.read("")
      rig.wait(.milliseconds(9_999))
      #expect(rig.take() == [])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["close"])
    }

    @Test func `the watch ends 2 minutes after the last change in the pasted text`() throws {
      var rig = try WatchRig.watching()
      rig.wait(.seconds(119))
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel")
      rig.wait(.seconds(5))
      #expect(rig.take() == ["judge \(fixed)", "show wersel > Vercel at the word", "hide"])
      try rig.read(fixed + " rano", caretAfter: "rano")
      rig.wait(.milliseconds(113_999))
      #expect(rig.take() == [])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["close"])
    }

    @Test func `a fix under way when the watch ends is finished and offered first`() throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Vercel")
      // Without a stop of 1 s the fix stays under way.
      var text = fixed
      for _ in 0..<241 {
        rig.wait(.milliseconds(500))
        text += " a"
        try rig.read(text)
      }
      #expect(rig.take() == [])
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel")
      rig.wait(.seconds(5))
      #expect(rig.take() == ["judge \(text)", "show wersel > Vercel at the word", "hide", "close"])
    }

    @Test func `an offer that waits for a dictation keeps the watch past 2 minutes`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      rig.send(.dictation(isActive: true))
      rig.wait(.seconds(150))
      rig.send(.dictation(isActive: false))
      rig.wait(.seconds(5))
      #expect(rig.take() == ["hide", "show wersel > Vercel at the word", "hide", "close"])
    }

    @Test func `a new paste has 2 minutes of its own`() throws {
      var rig = try WatchRig.watching()
      rig.wait(.seconds(50))
      rig.send(.pasted("Dodaj superbejs", into: FakeApps.chat))
      try rig.read("Dodaj superbejs")
      rig.wait(.milliseconds(119_999))
      #expect(rig.take() == ["open"])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["close"])
    }

    @Test func `a new paste starts over once the pending fix is judged`() throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Vercel")
      let old = try #require(rig.field)
      rig.send(.pasted("Dodaj superbejs", into: FakeApps.chat))
      #expect(rig.take() == ["judge \(fixed)", "open"])
      rig.send(.read(old, try #require(FieldText("Dodaj superbejs", selection: nil))))
      try rig.read("Dodaj superbejs")
      try rig.read("Dodaj Supabase", caretAfter: "Supabase")
      rig.wait(.seconds(1))
      #expect(rig.take() == ["judge Dodaj Supabase"])
    }
  }

  /// When an offer comes and goes.
  struct EditWatchOfferTests {
    private let fixed = WatchRig.fixed

    @Test func `an offer stays 5 s and does not come back for the same pair`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      rig.wait(.milliseconds(4_999))
      #expect(rig.take() == [])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["hide"])

      rig.send(.pasted(WatchRig.pasted, into: FakeApps.chat))
      try rig.read(WatchRig.pasted)
      try rig.read("Wdrażam to na Vercel Jutro")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel", "jutro > Jutro")
      #expect(rig.take() == ["open", "judge Wdrażam to na Vercel Jutro", "show jutro > Jutro at the word"])
    }

    @Test func `the pointer holds an offer, and it stays 2 s more at least`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      rig.wait(.milliseconds(4_500))
      try rig.answer(.hover(true))
      rig.wait(.seconds(30))
      try rig.answer(.hover(false))
      rig.wait(.milliseconds(1_999))
      #expect(rig.take() == [])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["hide"])
    }

    @Test func `an offer without a place shows in the pill`() throws {
      var rig = try WatchRig.watching()
      rig.spot = nil
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel")
      #expect(rig.take() == ["judge \(fixed)", "show wersel > Vercel in the pill"])
    }

    @Test func `an offer follows its word, and goes to the pill when the word is out of sight`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      let field = try #require(rig.field)
      rig.spot = WordSpot(word: WatchRig.spot.word.offsetBy(dx: 0, dy: 50), caret: nil)
      rig.send(.scrolled(field))
      #expect(rig.take() == ["move"])
      rig.wait(.seconds(3))
      rig.spot = nil
      rig.send(.scrolled(field))
      #expect(rig.take() == ["hide at once", "show wersel > Vercel in the pill"])
      rig.wait(.seconds(2))
      #expect(rig.take() == ["hide"])
    }

    @Test func `text of the person's own ends the offers for good`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      try rig.read(fixed + " r", caretAfter: " r")
      #expect(rig.take() == ["hide at once"])
      rig.wait(.seconds(10))
      #expect(rig.take() == [])
      // The next fix is judged with all of them, and the one let go stays away.
      try rig.read("Wdrażam to na Vercel Jutro r", caretAfter: "Jutro")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel", "jutro > Jutro")
      #expect(rig.take() == ["judge Wdrażam to na Vercel Jutro r", "show jutro > Jutro at the word"])
    }

    @Test func `a change of the offered word gives a new offer`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      try rig.read("Wdrażam to na Vercelu jutro", caretAfter: "Vercelu")
      #expect(rig.take() == ["hide at once"])
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel")
      #expect(rig.take() == ["judge \(fixed)", "show wersel > Vercel at the word"])
    }

    @Test func `an offer survives the send and goes with the next message`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      try rig.read("")
      rig.wait(.seconds(1))
      #expect(rig.take() == [])
      try rig.read("N")
      #expect(rig.take() == ["hide at once", "close"])
    }

    @Test func `a send before the field said where the word is shows the offer in the pill`() throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.seconds(1))
      rig.answersPlaces = false
      try rig.judge("wersel > Vercel")
      #expect(rig.take() == ["judge \(fixed)"])
      try rig.read("")
      #expect(rig.take() == ["show wersel > Vercel in the pill"])
    }

    @Test func `typing ends an offer that the pointer held for minutes`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      try rig.answer(.hover(true))
      rig.wait(.seconds(300))
      try rig.read(fixed + " r")
      #expect(rig.take() == ["hide at once", "close"])
    }

    @Test func `of two fixes the last one is offered first`() throws {
      let both = "Wdrażam to na Vercel Jutro"
      var rig = try WatchRig.watching()
      try rig.read(both, caretAfter: "Jutro")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel", "jutro > Jutro")
      #expect(rig.take() == ["judge \(both)", "show jutro > Jutro at the word"])
      rig.wait(.seconds(5))
      #expect(rig.take() == ["hide", "show wersel > Vercel at the word"])
      rig.wait(.seconds(5))
      #expect(rig.take() == ["hide"])
    }

    // MARK: Focus

    @Test func `Add saves the word, shows the check and leaves`() throws {
      var rig = try WatchRig.offering()
      let offer = try #require(rig.offer)
      _ = rig.take()
      rig.send(.answer(offer.id, .add("Vercel")))
      #expect(!offer.isBaseCertain(as: "Vercel"))
      #expect(rig.take() == ["save Vercel"])
      rig.wait(.seconds(10))
      #expect(rig.take() == [])
      rig.send(.saved(offer.id, true))
      rig.wait(.milliseconds(699))
      #expect(rig.take() == ["check"])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["hide"])
    }

    @Test func `an offer that could not be saved leaves without the check`() throws {
      var rig = try WatchRig.offering()
      let offer = try #require(rig.offer)
      _ = rig.take()
      rig.send(.answer(offer.id, .add("Vercel")))
      rig.send(.saved(offer.id, false))
      #expect(rig.take() == ["save Vercel", "hide"])
    }

    @Test(arguments: [false, true])
    func `a word that could not be saved is offered again at the next fix`(dictatesMeanwhile: Bool) throws {
      var rig = try WatchRig.offering()
      let offer = try #require(rig.offer)
      rig.send(.answer(offer.id, .add("Vercel")))
      if dictatesMeanwhile { rig.send(.dictation(isActive: true)) }
      rig.send(.saved(offer.id, false))
      rig.send(.dictation(isActive: false))
      _ = rig.take()
      try rig.read("Wdrażam to na Vercel Jutro")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel")
      #expect(rig.take() == ["judge Wdrażam to na Vercel Jutro", "show wersel > Vercel at the word"])
    }

    @Test func `while the word is typed nothing in the field ends the offer`() throws {
      var rig = try WatchRig.offering()
      let offer = try #require(rig.offer)
      _ = rig.take()
      rig.send(.answer(offer.id, .edit))
      rig.send(.focusLeft(try #require(rig.field)))
      try rig.read(fixed + " rano")
      rig.spot = nil
      rig.send(.scrolled(try #require(rig.field)))
      rig.wait(.seconds(60))
      #expect(rig.take() == [])
      rig.send(.answer(offer.id, .add("Vercel Inc")))
      #expect(offer.isBaseCertain(as: "Vercel Inc"))
      #expect(rig.take() == ["save Vercel Inc"])
    }

    @Test func `Escape gives the offer 2 s at least`() throws {
      var rig = try WatchRig.offering()
      let offer = try #require(rig.offer)
      _ = rig.take()
      rig.wait(.milliseconds(4_500))
      rig.send(.answer(offer.id, .edit))
      rig.wait(.seconds(10))
      rig.send(.answer(offer.id, .cancelEdit))
      rig.wait(.milliseconds(1_999))
      #expect(rig.take() == [])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["hide"])
    }

    @Test func `a click on an offer that is gone does not reach the next one`() throws {
      var rig = try WatchRig.watching()
      try rig.read("Wdrażam to na Vercel Jutro")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel", "jutro > Jutro")
      let first = try #require(rig.offer)
      rig.wait(.seconds(5))
      _ = rig.take()
      rig.send(.answer(first.id, .add("Vercel")))
      #expect(rig.take() == [])
    }

    // MARK: Dictation wins

    @Test func `an offer hides during a dictation and comes back for 2 s at least`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      rig.wait(.milliseconds(4_500))
      rig.send(.dictation(isActive: true))
      #expect(rig.take() == ["hide"])
      rig.wait(.seconds(30))
      #expect(rig.take() == [])
      rig.send(.dictation(isActive: false))
      rig.wait(.milliseconds(1_999))
      #expect(rig.take() == ["show wersel > Vercel at the word"])
      rig.wait(.milliseconds(1))
      #expect(rig.take() == ["hide"])
    }

    @Test func `a dictation judges a pending fix, and its offer waits for the end`() throws {
      var rig = try WatchRig.watching()
      try rig.read(fixed, caretAfter: "Vercel")
      rig.send(.dictation(isActive: true))
      try rig.judge("wersel > Vercel")
      #expect(rig.take() == ["judge \(fixed)"])
      rig.send(.dictation(isActive: false))
      #expect(rig.take() == ["show wersel > Vercel at the word"])
    }

    @Test func `after a second paste in the field the offer comes back at its word`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      rig.send(.dictation(isActive: true))
      try rig.read("I jeszcze raz. " + fixed)
      rig.send(.pasted("I jeszcze raz. ", into: FakeApps.chat))
      rig.send(.dictation(isActive: false))
      #expect(rig.take() == ["hide", "open"])
      try rig.read("I jeszcze raz. " + fixed)
      #expect(rig.take() == ["show wersel > Vercel at the word"])
    }

    @Test func `after a paste in another field the offer comes back in the pill`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      rig.send(.pasted("Nowy temat", into: FakeApps.chat))
      try rig.read("Nowy temat")
      #expect(rig.take() == ["hide", "open", "show wersel > Vercel in the pill"])
    }

    @Test func `a dictation closes the word being typed, and the offer comes back`() throws {
      var rig = try WatchRig.offering()
      let offer = try #require(rig.offer)
      _ = rig.take()
      rig.send(.answer(offer.id, .edit))
      rig.send(.dictation(isActive: true))
      rig.send(.answer(offer.id, .cancelEdit))
      #expect(rig.take() == ["hide"])
      rig.send(.dictation(isActive: false))
      rig.wait(.seconds(5))
      #expect(rig.take() == ["show wersel > Vercel at the word", "hide"])
    }

    @Test func `a dictation that starts while the word is saved ends its offer`() throws {
      var rig = try WatchRig.offering()
      let offer = try #require(rig.offer)
      _ = rig.take()
      rig.send(.answer(offer.id, .add("Vercel")))
      rig.send(.dictation(isActive: true))
      rig.send(.saved(offer.id, true))
      rig.send(.dictation(isActive: false))
      #expect(rig.take() == ["save Vercel", "hide"])
    }

    @Test func `an offer whose word changed during the dictation does not come back`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      rig.send(.dictation(isActive: true))
      try rig.read("Wdrażam to na Netlify jutro")
      rig.send(.dictation(isActive: false))
      #expect(rig.take() == ["hide"])
    }

    @Test func `another app in front ends the offer, and coming back does not bring it`() throws {
      var rig = try WatchRig.offering()
      _ = rig.take()
      rig.send(.appLeft)
      #expect(rig.take() == ["hide", "close"])
      try rig.read(fixed)
      try rig.read(WatchRig.pasted)
      rig.wait(.seconds(200))
      #expect(rig.take() == [])
    }

    // MARK: The switch

    enum Step: CaseIterable { case opening, pending, judging, waiting, shown, typed, saving, saved }

    @Test(arguments: Step.allCases)
    func `turned off, it hides what shows, leaves the field and does nothing more`(step: Step) throws {
      var rig = WatchRig()
      rig.send(.pasted(WatchRig.pasted, into: FakeApps.chat))
      if step != .opening {
        try rig.read(WatchRig.pasted)
        try rig.read(fixed, caretAfter: "Vercel")
      }
      if ![.opening, .pending].contains(step) { rig.wait(.seconds(1)) }
      var late: [EditWatch.Event] = [.dictation(isActive: true), .dictation(isActive: false), .tick]
      if step == .judging { late.append(try rig.judged(["wersel > Vercel"])) }
      if step == .waiting { rig.send(.dictation(isActive: true)) }
      if [.waiting, .shown, .typed, .saving, .saved].contains(step) { try rig.judge("wersel > Vercel") }
      if step == .typed { try rig.answer(.edit) }
      if [.saving, .saved].contains(step) { try rig.answer(.add("Vercel")) }
      if let offer = rig.offer {
        late += [.saved(offer.id, true), .answer(offer.id, .add("Vercel"))]
        if step == .saved { rig.send(.saved(offer.id, true)) }
      }
      let isShown = rig.offer != nil
      _ = rig.take()

      rig.send(.turnedOff)
      #expect(rig.take() == (isShown ? ["hide", "close"] : ["close"]))
      late.append(.pasted(WatchRig.pasted, into: FakeApps.chat))
      for event in late { rig.send(event) }
      #expect(rig.take() == [])
      #expect(rig.watch.nextDeadline == nil)
    }
  }
#endif
