#if FEATURE_LEARN_FROM_EDITS
  import CoreGraphics
  import DictationCore
  import Testing

  @testable import EditLearning
  @testable import VocabularyCore

  struct EditWatchWalkTests {
    @Test func `no order of events breaks the rules of the screen`() throws {
      var random = SplitMix(state: 20_270_101)
      var shown = 0
      var saved = 0
      var stale = 0
      for walk in 0..<10_000 {
        var world = World()
        for _ in 0..<40 { world.step(&random) }
        world.finish(typingOn: walk.isMultiple(of: 2))
        if let problem = world.problem {
          Issue.record("Walk \(walk): \(problem)")
          return
        }
        shown += world.shownCount
        saved += world.savedCount
        stale += world.staleCount
      }
      // The walks reach what they check.
      #expect(shown > 1_000)
      #expect(saved > 100)
      #expect(stale > 1_000)
    }
  }

  struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var mixed = state
      mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
      mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
      return mixed ^ (mixed >> 31)
    }
  }

  /// A person, a field and the screen around an `EditWatch`. Answers come late, in any order, or twice.
  private struct World {
    private static let words = [
      ("wersel", "Vercel"), ("superbejs", "Supabase"), ("figmie", "Figmie"), ("open vokali", "OpenVocally"),
    ]
    private static let pastes = ["na wersel i superbejs w figmie", "wersel", "open vokali"]

    private(set) var problem: String?
    private(set) var shownCount = 0
    private(set) var savedCount = 0
    private(set) var staleCount = 0

    private var watch = EditWatch()
    private var now = HostTime(nanoseconds: 1_000_000_000_000)
    private var text = ""
    private var pasted = pastes[0]
    private var openedAt: HostTime?
    /// When the person last may have changed the pasted text.
    private var changedAt: HostTime?
    private var field: RequestID?
    private var isOpen = false
    private var isDictating = false
    private var isOff = false
    private var judgements: [Judgement] = []
    private var locations: [RequestID] = []
    private var saves: [RequestID] = []
    /// The judgements that the person typed past before they came back.
    private var stale: Set<RequestID> = []
    private var onScreen: Offer?
    private var isWordTyped = false

    mutating func step(_ random: inout SplitMix) {
      pass(.milliseconds(Int.random(in: 0...900, using: &random)), onTime: .random(using: &random))
      switch Int.random(in: 0..<100, using: &random) {
      case 0..<8:
        isDictating = true
        send(.dictation(isActive: true))
      case 8..<18:
        isDictating = false
        send(.dictation(isActive: false))
      case 18..<24:
        pasted = Self.pastes.randomElement(using: &random) ?? pasted
        text = Bool.random(using: &random) ? pasted : "\(text) \(pasted)"
        send(.pasted(pasted, into: FakeApps.chat))
        read()
      case 24..<44:
        let (heard, written) = Self.words.randomElement(using: &random) ?? ("", "")
        changedAt = now
        type(text.replacing(heard, with: written))
      case 44..<47: type(text + " tak")
      case 47..<50:
        changedAt = now
        text = ""
        read()
        type(Self.words.randomElement(using: &random)?.1 ?? "")
      case 50..<53:
        text = ""
        read()
      case 53..<68:
        guard let judgement = judgements.randomElement(using: &random) else { return }
        if stale.contains(judgement.id) { staleCount += 1 }
        send(.judged(judgement, Self.fixes(in: judgement)))
      case 68..<84:
        guard let id = locations.randomElement(using: &random) else { return }
        send(.located(id, Bool.random(using: &random) ? WatchRig.spot : nil))
      case 84..<92:
        guard let onScreen else { return }
        let answers: [WordOfferAnswer] = [.hover(true), .hover(false), .edit, .cancelEdit, .add("Vercel")]
        guard let answer = answers.randomElement(using: &random) else { return }
        if answer == .edit { isWordTyped = true }
        if answer == .cancelEdit { isWordTyped = false }
        send(.answer(onScreen.id, answer))
      case 92..<96:
        if let id = saves.randomElement(using: &random) { send(.saved(id, .random(using: &random))) }
      case 96: if let field { send(.focusLeft(field)) }
      case 97: if let field { send(.scrolled(field)) }
      case 98:
        if let field { send(Bool.random(using: &random) ? .lost(field) : .appLeft) }
      default:
        guard Int.random(in: 0..<4, using: &random) == 0 else { return }
        send(.turnedOff)
        isOff = true
        if onScreen != nil { fail("an offer shows after the switch is off") }
      }
    }

    /// The person leaves every offer alone, and may write the rest of the message for minutes. Every offer has
    /// to go, and the field has to be left 2 minutes after the last fix, or after the last offers.
    mutating func finish(typingOn: Bool) {
      isDictating = false
      send(.dictation(isActive: false))
      let offers: Duration = .seconds(40)
      // A short name that was cleared may take four more words until they count as the next message.
      let last = (typingOn ? now.advanced(by: .seconds(12)) : max(openedAt ?? now, changedAt ?? now))
        .advanced(by: EditWatch.limit + .seconds(3))
      let limit = max(last, now).advanced(by: offers)
      for word in 0..<60 {
        if typingOn { type("\(text) \(word)") }
        for judgement in judgements.suffix(2) { send(.judged(judgement, Self.fixes(in: judgement))) }
        for id in locations.suffix(2) { send(.located(id, nil)) }
        if let onScreen {
          isWordTyped = false
          send(.answer(onScreen.id, .cancelEdit))
          send(.answer(onScreen.id, .hover(false)))
          send(.saved(onScreen.id, true))
        }
        pass(.seconds(3), onTime: true)
        if openedAt != nil, now > limit { return fail("a field is still read after its time") }
      }
      if onScreen != nil { fail("an offer never left") }
    }

    private mutating func type(_ newText: String) {
      guard newText != text else { return }
      if isOpen, !isDictating, !isWordTyped { stale.formUnion(judgements.map(\.id)) }
      text = newText
      read()
    }

    private mutating func read() {
      guard let field, let reading = FieldText(text, selection: nil) else { return }
      send(.read(field, reading))
      if !isOpen, reading.place(of: pasted) != nil { isOpen = watch.edit?.id == field }
    }

    private mutating func pass(_ duration: Duration, onTime: Bool) {
      let end = now.advanced(by: duration)
      while onTime, let deadline = watch.nextDeadline, deadline <= end, problem == nil {
        now = deadline
        send(.tick)
      }
      now = end
    }

    private static func fixes(in judgement: Judgement) -> [LearnedWord] {
      words.compactMap { heard, written in
        guard let range = judgement.pasted.string.range(of: heard),
          let place = judgement.edited.string.range(of: written)
        else { return nil }
        return LearnedWord(
          range: range, written: written, place: place, term: written, isBaseCertain: true)
      }
    }

    private mutating func send(_ event: EditWatch.Event) {
      let effects = watch.handle(event, at: now)
      if isOff, !effects.isEmpty { fail("something happened after the switch was off") }
      for effect in effects { apply(effect) }
      if let deadline = watch.nextDeadline, deadline <= now { fail("a deadline is in the past") }
      if case .dictation(isActive: true) = event, onScreen != nil { fail("an offer shows in a dictation") }
    }

    private mutating func apply(_ effect: EditWatch.Effect) {
      switch effect {
      case .open(let id, in: _): (field, isOpen, openedAt) = (id, false, now)
      case .close: (isOpen, openedAt) = (false, nil)
      case .judge(let judgement): judgements.append(judgement)
      case .locate(let id, _, in: _): locations.append(id)
      case .show(let offer, at: _):
        if onScreen != nil { fail("two offers at once") }
        if isDictating { fail("an offer came in a dictation") }
        if stale.contains(offer.judgement.id) { fail("a stale judgement gave an offer") }
        onScreen = offer
        isWordTyped = false
        shownCount += 1
      case .save(let offer, as: _):
        saves.append(offer.id)
        savedCount += 1
        isWordTyped = false
      case .move, .check: if onScreen == nil { fail("nothing shows to move or check") }
      case .hide:
        if onScreen == nil { fail("nothing shows to hide") }
        onScreen = nil
        isWordTyped = false
      }
    }

    private mutating func fail(_ message: String) { problem = problem ?? message }
  }
#endif
