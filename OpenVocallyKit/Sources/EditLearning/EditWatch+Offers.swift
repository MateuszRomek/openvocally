#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import VocabularyCore

  extension EditWatch {
    var offerDeadline: HostTime? {
      switch current?.phase {
      case .shown(let shown): shown.until
      case .saved(let until): until
      case .waiting, .locating, .saving, nil: nil
      }
    }

    mutating func expireOffer(at now: HostTime) {
      if current?.shown != nil { endForGood() }
      finish(at: now)
    }

    /// The word fixed last goes first, because the person looks at it. The others follow in text order.
    mutating func offer(_ words: [LearnedWord], from judgement: Judgement, at now: HostTime) {
      let last = words.filter { word in
        judgement.lastChange.map { word.place.lowerBound <= $0 && $0 <= word.place.upperBound } ?? false
      }
      for word in last + words {
        let offer = Offer(id: nextRequest(), word: word, judgement: judgement)
        guard !ended.contains(offer.pair), current?.offer.pair != offer.pair,
          !queue.contains(where: { $0.pair == offer.pair }), !isChanged(offer)
        else { continue }
        queue.append(offer)
      }
      present(at: now)
    }

    /// Shows the next offer, unless one shows already or has to wait.
    mutating func present(at now: HostTime) {
      if isDictating { return }
      if case .opening = field { return }
      if current == nil, !queue.isEmpty { current = Current(offer: queue.removeFirst()) }
      guard let current, case .waiting = current.phase else { return }
      if let edit, edit.sent == nil, let place = place(of: current.offer, in: edit) {
        let request = nextRequest()
        self.current?.phase = .locating(request)
        effects.append(.locate(request, place, in: edit.text))
      } else {
        show(at: spotBeforeSend(of: current.offer), now)
      }
    }

    private mutating func show(at spot: WordSpot?, _ now: HostTime) {
      guard let offer = current?.offer, let left = current?.left else { return }
      current?.phase = .shown(Current.Shown(spot: spot, until: now.advanced(by: left)))
      effects.append(.show(offer, at: spot))
    }

    mutating func located(_ request: RequestID, at spot: WordSpot?, _ now: HostTime) {
      if case .locating(request) = current?.phase { return show(at: spot, now) }
      guard let shown = current?.shown, shown.location == request else { return }
      current?.shown?.location = nil
      if let spot {
        guard spot != shown.spot else { return }
        current?.shown?.spot = spot
        effects.append(.move(spot))
      } else if !shown.isTyped {
        if let until = shown.until { current?.left = until.duration(since: now) }
        effects.append(.hide(atOnce: true))
        show(at: nil, now)
      }
    }

    mutating func locateShown() {
      guard let current, current.shown?.spot != nil, let edit, edit.sent == nil,
        let place = place(of: current.offer, in: edit)
      else { return }
      let request = nextRequest()
      self.current?.shown?.location = request
      effects.append(.locate(request, place, in: edit.text))
    }

    // MARK: The person

    mutating func take(_ answer: WordOfferAnswer, at now: HostTime) {
      guard let offer = current?.offer, var shown = current?.shown else { return }
      switch answer {
      case .hover(let isHovered): shown.isHovered = isHovered
      case .edit: shown.isTyped = true
      case .cancelEdit: shown.isTyped = false
      case .add(let word):
        endForGood()
        saving[offer.id] = offer.pair
        current?.phase = .saving
        effects.append(.save(offer, as: word))
        return
      }
      if shown.isHovered || shown.isTyped {
        rest(shown, at: now)
        shown.until = nil
      } else if shown.until == nil, let left = current?.left {
        shown.until = now.advanced(by: left)
      }
      current?.shown = shown
    }

    mutating func saved(_ id: RequestID, _ isSaved: Bool, at now: HostTime) {
      guard let pair = saving.removeValue(forKey: id) else { return }
      if !isSaved { ended.remove(pair) }
      guard current?.offer.id == id else { return }
      if isSaved {
        current?.phase = .saved(until: now.advanced(by: Self.checkStay))
        effects.append(.check)
      } else {
        finish(at: now)
      }
    }

    /// The person typed in the field. Offers that a fix in the pasted text cuts off come back with the next
    /// judgement, which has every fix. Text of the person's own ends them.
    mutating func typeOn(isFixing: Bool) {
      if !isFixing { ended.formUnion((queue + [current?.offer].compactMap(\.self)).map(\.pair)) }
      judging = []
      queue = []
      drop(atOnce: true)
    }

    mutating func dropChangedOffers() {
      queue.removeAll(where: isChanged)
      if let current, case .waiting = current.phase, isChanged(current.offer) { self.current = nil }
    }

    /// A dictation takes the screen. An offer whose word is being saved does not come back.
    mutating func pause(at now: HostTime) {
      switch current?.phase {
      case .shown(let shown):
        rest(shown, at: now)
        effects.append(.hide(atOnce: false))
        current?.phase = .waiting
      case .locating: current?.phase = .waiting
      case .saving, .saved: drop()
      case .waiting, nil: break
      }
    }

    /// The person went to another app, or turned the feature off.
    mutating func leave() {
      judging = []
      queue = []
      drop()
      close()
    }

    // MARK: The offer

    private mutating func rest(_ shown: Current.Shown, at now: HostTime) {
      guard let until = shown.until else { return }
      current?.left = max(until.duration(since: now), Self.rest)
    }

    private mutating func endForGood() {
      if let current { ended.insert(current.offer.pair) }
    }

    private mutating func finish(at now: HostTime) {
      drop()
      present(at: now)
    }

    private mutating func drop(atOnce: Bool = false) {
      switch current?.phase {
      case .shown, .saving, .saved: effects.append(.hide(atOnce: atOnce))
      case .waiting, .locating, nil: break
      }
      current = nil
    }

    private func place(of offer: Offer, in edit: Edit) -> Range<String.Index>? {
      TextChange(from: offer.judgement.edited, to: edit.text).moved(offer.word.place)
    }

    /// Whether the offered word is no longer in the field it was fixed in.
    private func isChanged(_ offer: Offer) -> Bool {
      guard let edit, edit.sent == nil, edit.id == offer.judgement.field else { return false }
      return place(of: offer, in: edit) == nil
    }

    /// The offer of a sent message stays where its word was.
    private func spotBeforeSend(of offer: Offer) -> WordSpot? {
      guard let edit, edit.id == offer.judgement.field, edit.text == offer.judgement.edited,
        let typed = edit.typed, typed.word.overlaps(offer.word.place)
      else { return nil }
      return typed.spot
    }
  }
#endif
