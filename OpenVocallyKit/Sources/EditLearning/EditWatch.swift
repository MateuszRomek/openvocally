#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import VocabularyCore

  /// Names one request, so that an answer to an older one changes nothing.
  struct RequestID: Sendable, Hashable {
    fileprivate let value: UInt64
  }

  /// A paste and what the person made of it, for `VocabularyStore.learnedWords`.
  struct Judgement: Sendable, Equatable {
    let id: RequestID
    /// The request that opened the field.
    let field: RequestID
    /// The field right after the paste, and the pasted text in it.
    let pasted: FieldText
    let paste: Range<String.Index>
    let edited: FieldText
  }

  /// A word to offer for the vocabulary.
  struct Offer: Sendable, Equatable {
    /// What makes two offers the same to the person.
    struct Pair: Hashable {
      let heard: String
      let term: String
    }

    let id: RequestID
    let word: LearnedWord
    let judgement: Judgement

    var heard: String { String(judgement.pasted.string[word.range]) }
    var pair: Pair { Pair(heard: heard.lowercased(), term: word.term) }

    /// A word the person typed themselves is the one they want.
    func isBaseCertain(as saved: String) -> Bool { word.isBaseCertain || saved != word.term }
  }

  /// Decides when a fix in the text just pasted is finished, and when its offer comes and goes, as a value.
  /// `handle` is a pure transition.
  ///
  /// It watches one paste at a time. Typing makes a judgement stale, a dictation or a send does not.
  struct EditWatch: Sendable {
    /// From the last key to the judgement.
    static let settle: Duration = .seconds(1)
    /// How long an offer stays.
    static let stay: Duration = .seconds(5)
    /// The least an offer stays after a dictation or the pointer held it up.
    static let rest: Duration = .seconds(2)
    /// How long the pasted text may take to appear in the field.
    static let pasteDelay: Duration = .seconds(3)
    /// The watch ends after this long without a change.
    static let patience: Duration = .seconds(120)
    /// How long the check shows once the word is saved.
    static let checkStay: Duration = .milliseconds(700)

    enum Event: Sendable {
      case pasted(String)
      /// A reading of the field that `.open` asked for, after every change of its text or caret.
      case read(RequestID, FieldText)
      /// The field lost the focus, and its app did not.
      case focusLeft(RequestID)
      /// The field scrolled, or its window moved.
      case scrolled(RequestID)
      /// The field can't be read any more.
      case lost(RequestID)
      /// Another app came to the front.
      case appLeft
      case dictation(isActive: Bool)
      case judged(Judgement, [LearnedWord])
      /// Nil when the app does not say where the word is.
      case located(RequestID, WordSpot?)
      case answer(RequestID, WordOfferAnswer)
      case saved(RequestID, Bool)
      /// The feature was turned off. Nothing comes after it.
      case turnedOff
      case tick
    }

    enum Effect: Sendable, Equatable {
      /// Read the field with the focus, and no other field from now on.
      case open(RequestID)
      /// Stop reading the field.
      case close
      case judge(Judgement)
      case locate(RequestID, Range<String.Index>, in: FieldText)
      /// Without a spot the offer shows in the pill.
      case show(Offer, at: WordSpot?)
      case move(WordSpot)
      case save(Offer, as: String)
      case check
      case hide(atOnce: Bool)
    }

    /// The pasted text and the edits to it.
    struct Edit: Sendable {
      struct Typed: Sendable {
        let word: Range<String.Index>
        let request: RequestID
        var spot: WordSpot?
      }

      let id: RequestID
      let pasted: FieldText
      let paste: Range<String.Index>
      /// The last reading, and after a send the last one before it.
      var text: FieldText
      var changedAt: HostTime
      var isPending = false
      /// The word typed last in `text`. Its place is asked for at once, because after a send it is too late.
      var typed: Typed?
      /// What the field held once the message was sent.
      var sent: FieldText?

    }

    enum Field: Sendable {
      case none
      case opening(RequestID, pasted: String, until: HostTime)
      case open(Edit)
    }

    struct Current: Sendable {
      struct Shown: Sendable {
        var spot: WordSpot?
        /// Nil while the pointer is on the offer or the word in it is being typed.
        var until: HostTime?
        var isHovered = false
        var isTyped = false
        /// Asked for after the field scrolled.
        var location: RequestID?
      }

      enum Phase: Sendable {
        /// For the end of a dictation, or for the field to open.
        case waiting
        case locating(RequestID)
        case shown(Shown)
        case saving
        case saved(until: HostTime)
      }

      let offer: Offer
      var left = EditWatch.stay
      var wasShown = false
      var phase = Phase.waiting

      var shown: Shown? {
        get { if case .shown(let shown) = phase { shown } else { nil } }
        set { if let newValue { phase = .shown(newValue) } }
      }
    }

    var field = Field.none
    /// The judgements under way.
    var judging: Set<RequestID> = []
    var current: Current?
    var queue: [Offer] = []
    /// The offers the person ended in this session, by adding the word or by letting it go.
    var ended: Set<Offer.Pair> = []
    var isDictating = false
    private var isOff = false
    private var lastRequest: UInt64 = 0
    var effects: [Effect] = []

    /// When the next `.tick` is due, or nil when nothing waits on time.
    var nextDeadline: HostTime? {
      var opening: HostTime?
      if case .opening(_, _, let until) = field { opening = until }
      return [opening, settleDeadline, patienceDeadline, offerDeadline].compactMap(\.self).min()
    }

    mutating func handle(_ event: Event, at now: HostTime) -> [Effect] {
      guard !isOff else { return [] }
      effects = []
      apply(event, at: now)
      // The event goes first: a click on Add in the last moment counts.
      while let deadline = nextDeadline, deadline <= now { expire(at: now) }
      if edit?.sent != nil, current == nil, queue.isEmpty, judging.isEmpty { close() }
      return effects
    }

    private mutating func apply(_ event: Event, at now: HostTime) {
      switch event {
      case .pasted(let text):
        judgeSettling()
        pause(at: now)
        let id = nextRequest()
        field = .opening(id, pasted: text, until: now.advanced(by: Self.pasteDelay))
        effects.append(.open(id))
      case .read(let id, let text):
        read(text, of: id, at: now)
      case .focusLeft(let id):
        if edit?.id == id { judgeSettling() }
      case .scrolled(let id):
        if edit?.id == id { locateShown() }
      case .lost(let id):
        lose(id, at: now)
      case .appLeft:
        leave()
      case .dictation(let isActive):
        guard isActive != isDictating else { return }
        isDictating = isActive
        if isActive {
          judge()
          pause(at: now)
        } else {
          present(at: now)
        }
      case .judged(let judgement, let words):
        guard judging.remove(judgement.id) != nil else { return }
        offer(words, from: judgement, at: now)
      case .located(let id, let spot):
        if edit?.typed?.request == id {
          edit?.typed?.spot = spot
        } else {
          located(id, at: spot, now)
        }
      case .answer(let id, let answer):
        if current?.offer.id == id { take(answer, at: now) }
      case .saved(let id, let isSaved):
        if current?.offer.id == id { saved(isSaved, at: now) }
      case .turnedOff:
        leave()
        ended = []
        isOff = true
      case .tick:
        break
      }
    }

    private mutating func expire(at now: HostTime) {
      if case .opening(_, _, let until) = field, until <= now {
        close()
        present(at: now)
      } else if let settleDeadline, settleDeadline <= now {
        judge()
      } else if let patienceDeadline, patienceDeadline <= now {
        close()
      } else {
        expireOffer(at: now)
      }
    }

    mutating func nextRequest() -> RequestID {
      lastRequest += 1
      return RequestID(value: lastRequest)
    }

    // MARK: The field

    var edit: Edit? {
      get { if case .open(let edit) = field { edit } else { nil } }
      set { if let newValue { field = .open(newValue) } }
    }

    /// Whether a change of the text is the person's typing. During a dictation it is our own paste, and while
    /// the word is typed in the offer the field has no keys.
    private var isTyping: Bool { !isDictating && current?.shown?.isTyped != true }

    private var settleDeadline: HostTime? {
      guard let edit, edit.isPending, isTyping else { return nil }
      return edit.changedAt.advanced(by: Self.settle)
    }

    private var patienceDeadline: HostTime? {
      current == nil ? edit?.changedAt.advanced(by: Self.patience) : nil
    }

    private mutating func read(_ text: FieldText, of id: RequestID, at now: HostTime) {
      switch field {
      case .opening(id, let pasted, _):
        guard let paste = text.place(of: pasted) else { return }
        field = .open(Edit(id: id, pasted: text, paste: paste, text: text, changedAt: now))
        present(at: now)
      case .open(let edit) where edit.id == id:
        if let sent = edit.sent {
          readNextMessage(text, after: sent)
        } else {
          readEdit(text, of: edit, at: now)
        }
      case .none, .opening, .open:
        break
      }
    }

    private mutating func readEdit(_ text: FieldText, of old: Edit, at now: HostTime) {
      let change = TextChange(from: old.text, to: text)
      if change.isEmpty {
        guard let word = old.typed?.word, let caret = text.selection else { return }
        let isInWord = caret.lowerBound >= word.lowerBound && caret.upperBound <= word.upperBound
        if !isInWord { judgeSettling() }
        return
      }
      guard !Self.isSent(old.text, leaving: text) else { return send(leaving: text, at: now) }
      edit?.text = text
      edit?.changedAt = now
      edit?.typed = nil
      let isPending = !text.string.contains(old.pasted.string[old.paste])
      edit?.isPending = isPending
      guard isTyping else { return dropChangedOffers() }
      typeOn()
      guard isPending, let word = text.word(around: change.inserted) else { return }
      let request = nextRequest()
      edit?.typed = Edit.Typed(word: word, request: request)
      effects.append(.locate(request, word, in: text))
    }

    /// No word is left, but a single one may have been replaced by typing over it.
    private static func isSent(_ text: FieldText, leaving rest: FieldText) -> Bool {
      let (words, left) = (text.words, rest.words)
      return left.isEmpty ? !words.isEmpty : words.count > 1 && words.isDisjoint(with: left)
    }

    private mutating func send(leaving rest: FieldText, at now: HostTime) {
      judge()
      edit?.sent = rest
      // The word is not in the field any more.
      if case .locating = current?.phase { current?.phase = .waiting }
      present(at: now)
    }

    private mutating func readNextMessage(_ text: FieldText, after sent: FieldText) {
      edit?.sent = text
      if isTyping, !text.words.isEmpty, !TextChange(from: sent, to: text).isEmpty { typeOn() }
    }

    /// An app may take the whole field away when it sends the message, so this is the same as a send.
    private mutating func lose(_ id: RequestID, at now: HostTime) {
      if case .opening(id, _, _) = field {
        close()
        present(at: now)
      } else if let edit, edit.id == id, edit.sent == nil {
        send(leaving: edit.text, at: now)
      }
    }

    /// Judges a fix that the person just typed, without the rest of its `settle` time.
    private mutating func judgeSettling() {
      if settleDeadline != nil { judge() }
    }

    private mutating func judge() {
      guard let edit, edit.isPending else { return }
      self.edit?.isPending = false
      let judgement = Judgement(
        id: nextRequest(), field: edit.id, pasted: edit.pasted, paste: edit.paste, edited: edit.text)
      judging.insert(judgement.id)
      effects.append(.judge(judgement))
    }

    mutating func close() {
      if case .none = field { return }
      field = .none
      effects.append(.close)
    }
  }
#endif
