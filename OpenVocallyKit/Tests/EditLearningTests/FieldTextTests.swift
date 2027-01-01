#if FEATURE_LEARN_FROM_EDITS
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
      _ = opening.handle(.pasted("wersel"), at: rig.now)
      let values: [Any] = [
        offer, offer.pair, offer.judgement, judged, EditWatch.Event.pasted("wersel"),
        EditWatch.Event.answer(offer.id, .add("Vercel")), rig.effects, rig.watch, rig.watch.field, opening,
        opening.field,
      ]
      for value in values {
        var dumped = ""
        dump(value, to: &dumped)
        for printed in ["\(value)", String(reflecting: value), dumped] {
          #expect(!printed.contains("wersel") && !printed.contains("Vercel"))
        }
      }
    }

    @Test func `a text over 100,000 characters is refused`() {
      #expect(FieldText(String(repeating: "a", count: 100_000), selection: nil) != nil)
      #expect(FieldText(String(repeating: "a", count: 100_001), selection: nil) == nil)
    }

    @Test func `the paste is found past an emoji and with the spaces of a web editor`() throws {
      let text = try field("👩‍💻 na\u{a0}wersel jutro")
      let place = try #require(text.place(of: "na wersel"))
      #expect(NSRange(place, in: text.string) == NSRange(location: 6, length: 9))
      #expect(text.place(of: "na\u{a0}wersel") == place)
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
  }
#endif
