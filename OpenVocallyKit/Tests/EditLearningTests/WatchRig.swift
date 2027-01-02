#if FEATURE_LEARN_FROM_EDITS
  import CoreGraphics
  import DictationCore
  import Foundation
  import Testing

  @testable import EditLearning
  @testable import VocabularyCore

  /// An `EditWatch` with a clock and a field that says where its words are. The test answers judgements and
  /// saves.
  struct WatchRig {
    static let spot = WordSpot(word: CGRect(x: 100, y: 400, width: 40, height: 16), caret: nil)
    static let pasted = "Wdrażam to na wersel jutro"
    static let fixed = "Wdrażam to na Vercel jutro"

    var watch = EditWatch()
    var now = HostTime(nanoseconds: 1_000_000_000_000)
    /// What the field answers when asked for a word's place.
    var spot: WordSpot? = Self.spot
    var answersPlaces = true
    /// The effects since `take()`, without `locate`, which the rig answers at once.
    private(set) var effects: [EditWatch.Effect] = []
    private(set) var field: RequestID?
    /// The last judgement asked for.
    private(set) var judgement: Judgement?
    /// The offer shown last.
    private(set) var offer: Offer?

    mutating func send(_ event: EditWatch.Event) {
      for effect in watch.handle(event, at: now) {
        switch effect {
        case .locate(let id, _, in: _):
          if answersPlaces { send(.located(id, spot)) }
          continue
        case .open(let id, in: _): field = id
        case .judge(let asked): judgement = asked
        case .show(let shown, at: _): offer = shown
        default: break
        }
        effects.append(effect)
      }
    }

    /// Lets the time pass, with a tick at each deadline on the way.
    mutating func wait(_ duration: Duration) {
      let end = now.advanced(by: duration)
      while let deadline = watch.nextDeadline, deadline <= end {
        now = max(now, deadline)
        send(.tick)
      }
      now = end
    }

    mutating func read(_ text: String, caretAfter word: String? = nil, caret: Int? = nil) throws {
      let caret =
        try caret ?? word.map { NSRange(try #require(text.range(of: $0)).upperBound..., in: text).location }
      let reading = try #require(FieldText(text, selection: caret.map { NSRange(location: $0, length: 0) }))
      send(.read(try #require(field), reading))
    }

    mutating func answer(_ answer: WordOfferAnswer) throws {
      send(.answer(try #require(offer).id, answer))
    }

    /// Answers `judgement` with the words fixed, as "heard > written".
    mutating func judge(_ fixes: String...) throws {
      send(try judged(fixes))
    }

    func judged(_ fixes: [String]) throws -> EditWatch.Event {
      let judgement = try #require(judgement)
      let words = try fixes.map { fix in
        let sides = fix.components(separatedBy: " > ")
        return LearnedWord(
          range: try #require(judgement.pasted.string.range(of: sides[0])), written: sides[1],
          place: try #require(judgement.edited.string.range(of: sides[1])), term: sides[1],
          isBaseCertain: false)
      }
      return .judged(judgement, words)
    }

    mutating func takeEffects() -> [EditWatch.Effect] {
      defer { effects = [] }
      return effects
    }

    /// The effects since the last call, in words.
    mutating func take() -> [String] {
      defer { effects = [] }
      return effects.map(\.name)
    }

    // MARK: Ways to start

    static func watching(_ pasted: String = pasted) throws -> WatchRig {
      var rig = WatchRig()
      rig.send(.pasted(pasted, into: FakeApps.chat))
      try rig.read(pasted)
      _ = rig.take()
      return rig
    }

    /// The offer of Vercel shows at the word, and `effects` begins with it.
    static func offering() throws -> WatchRig {
      var rig = try watching()
      try rig.read(fixed, caretAfter: "Vercel")
      rig.wait(.seconds(1))
      try rig.judge("wersel > Vercel")
      #expect(rig.effects.map(\.name) == ["judge \(fixed)", "show wersel > Vercel at the word"])
      return rig
    }
  }

  extension EditWatch.Effect {
    var name: String {
      switch self {
      case .open: "open"
      case .close: "close"
      case .judge(let judgement): "judge \(judgement.edited.string)"
      case .locate(_, let range, in: let text): "locate \(text.string[range])"
      case .show(let offer, let spot):
        "show \(offer.heard) > \(offer.word.term) \(spot == nil ? "in the pill" : "at the word")"
      case .move: "move"
      case .save(_, as: let word): "save \(word)"
      case .check: "check"
      case .hide(let atOnce): atOnce ? "hide at once" : "hide"
      }
    }
  }
#endif
