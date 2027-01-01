#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Testing

  @testable import EditLearning

  /// Someone without a vocabulary fixes word after word of one pasted text.
  struct ManyFixesTests {
    @Test(arguments: [0.5, 1.5, 4])
    func `each of five words fixed one after the other is offered`(pause: Double) throws {
      var person = try Person()
      for word in Person.words {
        try person.fix(word)
        try person.wait(.seconds(pause))
      }
      // A pause that lets the fix be judged shows the word just fixed.
      if pause > 1 { #expect(person.shows == Person.words.map(\.written)) }
      try person.wait(.seconds(30))
      #expect(person.done == ["Figma", "Vercel", "Supabase", "Stripe", "GitHub"])
      try person.expectClosed()
    }

    @Test(arguments: [0.5, 1.5, 4])
    func `a word added between the fixes is saved once, and the others are offered`(pause: Double) throws {
      var person = try Person()
      person.adds = ["Vercel", "Figma"]
      for word in Person.words {
        try person.fix(word)
        try person.wait(.seconds(pause))
      }
      try person.wait(.seconds(30))
      #expect(person.done.sorted() == Person.words.map(\.written).sorted())
      #expect(person.saved == person.adds)
      try person.expectClosed()
    }

    @Test(arguments: [0.5, 1.5, 4])
    func `the rest of the message typed for 3 minutes ends the offers and the watch`(pause: Double) throws {
      var person = try Person()
      for word in Person.words { try person.fix(word) }
      try person.wait(.seconds(2))
      #expect(person.shows.count == 1)
      let end = person.rig.now.advanced(by: .seconds(180))
      while person.rig.now < end {
        try person.type(" i dalej")
        #expect(person.onScreen == nil)
        try person.wait(.seconds(pause))
      }
      #expect(person.shows == ["Figma"])
      #expect(person.isClosed)
    }

    @Test func `in any order, pace and mix every word is offered or saved once`() throws {
      var random = SplitMix(state: 20_270_102)
      for walk in 0..<500 {
        var person = try Person()
        person.adds = Set(Person.words.map(\.written).filter { _ in .random(using: &random) })
        for word in Person.words.shuffled(using: &random) {
          try person.fix(word, pace: .milliseconds(Int.random(in: 40...1_500, using: &random)))
          if Int.random(in: 0..<4, using: &random) == 0 { try person.dictateIntoNothing() }
          try person.wait(.milliseconds(Int.random(in: 0...7_000, using: &random)))
        }
        if Bool.random(using: &random) {
          // A fix that was not judged yet may still be offered at the first stop, and not at a later one.
          try person.type(" i")
          try person.wait(.milliseconds(1_500))
          try person.type(" dalej")
          let shows = person.shows
          for _ in 0..<60 {
            try person.type(" i dalej")
            try person.wait(.seconds(3))
          }
          #expect(person.shows == shows, "walk \(walk)")
        } else {
          try person.wait(.seconds(30))
          #expect(person.done.sorted() == Person.words.map(\.written).sorted(), "walk \(walk)")
          #expect(person.saved == person.adds, "walk \(walk)")
        }
        try person.expectClosed()
      }
    }
  }

  /// Fixes words letter by letter, and adds some when they are offered. The rule answers at once.
  private struct Person {
    typealias Fix = (heard: String, written: String)
    /// The last one ends the paste, where the person's own text goes on.
    static let words: [Fix] = [
      ("wersel", "Vercel"), ("superbejs", "Supabase"), ("strajp", "Stripe"), ("githab", "GitHub"),
      ("figmo", "Figma"),
    ]

    var rig: WatchRig
    /// The words to add as soon as they are offered.
    var adds: Set<String> = []
    private(set) var saved: Set<String> = []
    /// The words that were added, or offered for the whole time.
    private(set) var done: [String] = []
    private(set) var shows: [String] = []
    private(set) var onScreen: String?
    private(set) var isClosed = false
    private var text = "wersel i superbejs oraz strajp potem githab i figmo"

    init() throws { rig = try WatchRig.watching(text) }

    mutating func fix(_ word: Fix, pace: Duration = .milliseconds(80)) throws {
      let place = try #require(text.range(of: word.heard))
      let (before, after) = (text[..<place.lowerBound], text[place.upperBound...])
      for count in 0...word.written.count {
        if count > 0 { try wait(pace) }
        text = "\(before)\(word.written.prefix(count))\(after)"
        try rig.read(text)
        try answer()
      }
    }

    mutating func type(_ own: String) throws {
      text += own
      try rig.read(text)
      try answer()
    }

    mutating func dictateIntoNothing() throws {
      rig.send(.dictation(isActive: true))
      try answer()
      try wait(.seconds(2))
      rig.send(.dictation(isActive: false))
      try answer()
    }

    mutating func wait(_ duration: Duration) throws {
      let end = rig.now.advanced(by: duration)
      while let deadline = rig.watch.nextDeadline, deadline <= end {
        rig.wait(deadline.duration(since: rig.now))
        try answer()
      }
      rig.wait(end.duration(since: rig.now))
    }

    mutating func expectClosed() throws {
      try wait(EditWatch.limit)
      #expect(isClosed)
      #expect(onScreen == nil)
    }

    private mutating func answer() throws {
      for effect in rig.takeEffects() {
        switch effect {
        case .judge(let judgement):
          let fixes = Self.words.filter { judgement.edited.string.contains($0.written) }
          rig.send(try rig.judged(fixes.map { "\($0.heard) > \($0.written)" }))
          try answer()
        case .show(let offer, at: _):
          let word = offer.word.term
          #expect(!done.contains(word), "\(word) came back")
          #expect(onScreen == nil)
          onScreen = word
          shows.append(word)
          guard adds.contains(word) else { break }
          try rig.answer(.add(word))
          rig.send(.saved(offer.id, true))
          saved.insert(word)
          done.append(word)
          try answer()
        case .hide(let atOnce):
          // A dictation hides an offer too, and it comes back.
          if !atOnce, let onScreen, !saved.contains(onScreen), !rig.watch.isDictating {
            done.append(onScreen)
          }
          onScreen = nil
        case .close: isClosed = true
        default: break
        }
      }
    }
  }
#endif
