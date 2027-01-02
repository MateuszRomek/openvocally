#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Foundation
  import Testing

  @testable import EditLearning

  struct FieldTextTests {
    private func field(_ text: String, caret: Int? = nil) throws -> FieldText {
      try #require(FieldText(text, selection: caret.map { NSRange(location: $0, length: 0) }))
    }

    @Test func `it prints only its length`() throws {
      struct Holder { let text: FieldText }
      let text = try field("hasło123", caret: 3)
      var dumped = ""
      dump(Holder(text: text), to: &dumped)
      for printed in ["\(text)", String(reflecting: text), "\([text])", "\(Holder(text: text))", dumped] {
        #expect(!printed.contains("has"))
        #expect(printed.contains("FieldText(8)"))
      }
    }

    @Test func `nothing the watch takes, returns or holds prints a word`() throws {
      var rig = try WatchRig.offering()
      let offer = try #require(rig.offer)
      let judged = try rig.judged(["wersel > Vercel"])
      rig.send(.answer(offer.id, .add("Vercel")))
      var opening = EditWatch()
      _ = opening.handle(.pasted("wersel", into: FakeApps.chat), at: rig.now)
      let values: [Any] = [
        offer, offer.pair, offer.judgement, judged, EditWatch.Event.pasted("wersel", into: FakeApps.chat),
        EditWatch.Event.answer(offer.id, .add("Vercel")), rig.effects, rig.watch, rig.watch.field, opening,
        opening.field, WordOfferAnswer.add("Vercel"),
        OfferChange.show(word: "Vercel", heardAs: "wersel", at: nil, answer: { _ in }),
      ]
      for value in values {
        var dumped = ""
        dump(value, to: &dumped)
        for printed in ["\(value)", String(reflecting: value), dumped] {
          #expect(!printed.contains("wersel") && !printed.contains("Vercel"))
        }
      }
    }

    @Test func `a text over 20,000 characters is refused`() {
      #expect(FieldText(String(repeating: "a", count: 20_000), selection: nil) != nil)
      #expect(FieldText(String(repeating: "a", count: 20_001), selection: nil) == nil)
    }

    @Test func `the paste is found past an emoji and with the spaces of a web editor`() throws {
      let text = try field("👩‍💻 na\u{a0}wersel jutro")
      let place = try #require(text.place(of: "na wersel"))
      #expect(NSRange(place, in: text.string) == NSRange(location: 6, length: 9))
      #expect(text.place(of: "na\u{a0}wersel") == place)
    }

    @Test(arguments: [
      ("It's \"wersel\"", "It\u{2019}s \u{201c}wersel\u{201d}"), ("na wersel ", "na wersel"),
      ("na\nwersel", "na\u{2029}wersel"),
    ])
    func `the paste is found when the app changed its quotes, line breaks or end`(
      pasted: String, inField: String
    ) throws {
      let text = try field("👩‍💻 \(inField)")
      let place = try #require(text.place(of: pasted))
      #expect(NSRange(place, in: text.string) == NSRange(location: 6, length: inField.utf16.count))
    }

    @Test(arguments: [
      ("to", "I go tomorrow", false), ("to", "onto it", false), ("wersel", "werselu", false),
      ("to", "tomorrow I go to it", true), ("to", "(to)", true), (", to", "już, to jest", true),
      ("na wersel.", "na wersel.Tak", true),
    ])
    func `the paste is found only as whole words`(pasted: String, inField: String, isFound: Bool) throws {
      #expect((try field(inField).place(of: pasted) != nil) == isFound)
    }

    @Test func `a paste of spaces alone is found nowhere`() throws {
      #expect(try field("na wersel", caret: 0).place(of: " \n") == nil)
    }

    @Test(arguments: [
      ("ok, see you", 11, false), ("ok, see you", 0, false), ("see you ok", 10, true),
      ("see you ok \n", 12, true), ("ok now", 3, true),
    ])
    func `a paste that the caret does not follow is not this paste`(
      inField: String, caret: Int, isFound: Bool
    ) throws {
      #expect((try field(inField, caret: caret).place(of: "ok ") != nil) == isFound)
    }

    @Test(arguments: [
      ("na wersel jutro rano", "na wersel jutro rano", 0, true),
      ("na wersel jutro rano", "na wersel jutro rano", 19, true),
      ("na wersel jutro rano", "na wersel jutro rano i tak", 26, true),
      ("na wersel jutro rano", "na wersel jutro rano, na wersel jutro rano", 0, false),
      ("na wersel jutro", "na wersel jutro i tak", 21, false),
    ])
    func `a paste of four words is found once the caret is elsewhere, if it stands there once`(
      pasted: String, inField: String, caret: Int, isFound: Bool
    ) throws {
      #expect((try field(inField, caret: caret).place(of: pasted) != nil) == isFound)
    }

    @Test func `of two places the paste is the one that ends at the caret`() throws {
      let text = "na wersel i na wersel"
      #expect(try field(text).place(of: "na wersel") == nil)
      let second = try field(text, caret: 21)
      #expect(second.place(of: "na wersel")?.upperBound == second.string.endIndex)
      let first = try field(text, caret: 9)
      #expect(first.place(of: "na wersel")?.lowerBound == first.string.startIndex)
    }

    @Test(arguments: [
      ("na Vercel i", "już na Vercel i", "Vercel"), ("na Vercel i", "na Vercel i tak", "Vercel"),
      ("na Vercel", "na Vercel.", "Vercel"), ("🙂 Vercel", "🙃🙃 Vercel", "Vercel"),
      ("na Vercel i", "na Vercelu i", nil), ("na Vercel i", "na Verce i", nil), ("na Vercel", "", nil),
      ("na Vercel", "na super Vercel", "Vercel"), ("na Vercel", "na superVercel", nil),
    ])
    func `a word is followed across a change until the change reaches it`(
      old: String, new: String, expected: String?
    ) throws {
      let (old, new) = (try field(old), try field(new))
      let word = try #require(old.string.range(of: "Vercel"))
      #expect(TextChange(from: old, to: new).moved(word).map { String(new.string[$0]) } == expected)
    }

    /// What the person does to the pasted `na wersel` in `Hej, na wersel.`, one change after the other.
    @Test(arguments: [
      // The whole last word goes, and another comes letter by letter.
      (["Hej, na .", "Hej, na V.", "Hej, na Ve."], [true, true, true], "na Ve"),
      (
        ["Hej, na werselu.", "Hej, na werselu i.", "Hej, na werselu ij."], [true, false, false], "na werselu"
      ),
      (["Hej,  wersel.", "Hej, N wersel.", "Hej, Na wersel."], [true, true, true], "Na wersel"),
      (["Hejka, na wersel.", "Hejka, na Vercel."], [false, true], "na Vercel"),
      (["Hej, na, wersel.", "Hej, wersel.", "Hej, wersel. Tak"], [true, true, false], "wersel"),
    ])
    func `a change is in the pasted text or beside it`(
      texts: [String], isInside: [Bool], left: String
    ) throws {
      var text = try field("Hej, na wersel.")
      var part = try #require(text.place(of: "na wersel"))
      var end: String.Index?
      var found: [Bool] = []
      for next in try texts.map({ try field($0) }) {
        let change = TextChange(from: text, to: next)
        let (moved, isInside) = change.followed(part, after: end)
        (text, part, end) = (next, moved, isInside ? change.inserted.upperBound : nil)
        found.append(isInside)
      }
      #expect(found == isInside)
      #expect(text.string[part] == left)
    }
  }
#endif
