#if FEATURE_LEARN_FROM_EDITS
  import AppKit
  import OverlayCore

  /// What the person did with an offer.
  public enum WordOfferAnswer: Sendable, Equatable {
    /// The pointer came onto the offer or left it.
    case hover(Bool)
    /// The word has the keyboard until `cancelEdit` or `add`.
    case edit
    case cancelEdit
    /// The word as offered or as typed. Answer with `check()` once it is saved, or with `hide()`.
    case add(String)
  }

  /// Offers a corrected word for the vocabulary, in a capsule at the word or in the dictation pill.
  ///
  /// It draws and reports, and decides nothing about time: the caller says when an offer comes and
  /// goes. In the pill a dictation covers the offer by itself. The capsule stays until `hide`.
  @MainActor public final class WordOfferHost {
    public var onAnswer: (WordOfferAnswer) -> Void = { _ in }

    private let pill: PillHost
    /// New for every word. It has to be ordered out to give the keys back, and macOS can then lose it to
    /// full-screen Spaces, as `PillPanel.prewarm` says.
    private(set) var field: WordFieldPanel
    private let takesKeys: Bool
    private(set) lazy var capsule = CapsulePanel(reduceMotion: reduceMotion, actions: presses) {
      [weak self] in
      self?.pointerMoved()
    }
    private let watch = PointerWatch()
    private var offer: WordOffer?
    /// nil while the offer is in the pill.
    private var spot: WordSpot?
    private var isHovered = false
    private let reduceMotion: Bool?
    private let displays: @MainActor () -> [OverlayDisplay]
    private let pointer: @MainActor () -> CGPoint

    public convenience init(pill: PillHost) {
      self.init(
        pill: pill, displays: OverlayDisplay.connected, pointer: { NSEvent.mouseLocation }, takesKeys: true,
        reduceMotion: nil)
    }

    init(
      pill: PillHost, displays: @escaping @MainActor () -> [OverlayDisplay],
      pointer: @escaping @MainActor () -> CGPoint, takesKeys: Bool, reduceMotion: Bool?
    ) {
      self.pill = pill
      self.displays = displays
      self.pointer = pointer
      self.reduceMotion = reduceMotion
      self.takesKeys = takesKeys
      field = WordFieldPanel(takesKeys: takesKeys)
      capsule.model.onMove = { [weak self] in self?.placeField() }
      pill.onOfferPress = presses
      pill.onOfferChange = { [weak self] in self?.pillChanged() }
      pill.onOfferMove = { [weak self] in self?.placeField() }
    }

    /// Takes the place of the offer before it. Without a `spot`, or without room there, it shows in the
    /// pill.
    public func show(_ word: String, heardAs heard: String, at spot: WordSpot?) {
      if offer != nil, self.spot != nil || spot != nil { hide(atOnce: true) }
      field.end()
      isHovered = false
      offer = WordOffer(heard: heard, word: word)
      self.spot = spot
      draw()
      if self.spot != nil, let offer { pill.announce(offer.question, .medium) }
    }

    /// The word moved in its app. Does nothing for an offer in the pill. Without room there the offer goes
    /// to the pill, but not while the word is being typed.
    public func move(to spot: WordSpot) {
      guard let offer, self.spot != nil else { return }
      self.spot = spot
      if !place(), offer.step != .editing { draw() }
    }

    /// The word is saved.
    public func check() {
      guard offer != nil else { return }
      offer?.step = .added
      draw()
    }

    /// `atOnce` drops the capsule without its fade, for a person who types on next to it.
    public func hide(atOnce: Bool = false) {
      guard offer != nil else { return }
      offer = nil
      isHovered = false
      field.end()
      guard spot != nil else { return pill.show(nil) }
      leaveWord(atOnce: atOnce)
    }

    private func leaveWord(atOnce: Bool) {
      spot = nil
      watch.stop()
      capsule.hide(atOnce: atOnce)
      _ = capsule.takePointer(at: nil)
    }

    public enum Part: Sendable { case word, add }

    /// A click sent straight to the offer's own panel, for a test or a Debug harness. The real pointer
    /// stays where it is.
    public func click(_ part: Part) {
      guard let highlight, let window = spot == nil ? pill.shownOffer?.window : capsule.panel else { return }
      let x =
        switch part {
        case .word: highlight.midX
        case .add: highlight.maxX + OfferForm.gap + OfferLine.addWidth / 2
        }
      let point = window.convertPoint(fromScreen: CGPoint(x: x, y: highlight.midY))
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
          pressure: type == .leftMouseDown ? 1 : 0
        ).map(window.sendEvent)
      }
    }

    private var presses: OfferActions {
      OfferActions(
        edit: { [weak self] in self?.edit() }, add: { [weak self] in self?.add() })
    }

    private func edit() {
      guard offer?.step == .offered else { return }
      offer?.step = .editing
      draw()
      guard let offer, let highlight else { return cancelEdit() }
      field = WordFieldPanel(takesKeys: takesKeys)
      field.onReturn = { [weak self] in self?.add() }
      field.onCancel = { [weak self] in self?.cancelEdit() }
      field.open(offer.word, over: highlight)
      onAnswer(.edit)
    }

    private func cancelEdit() {
      guard offer?.step == .editing else { return }
      field.end()
      offer?.step = .offered
      draw()
      onAnswer(.cancelEdit)
    }

    private func add() {
      guard let offer, offer.step == .offered || offer.step == .editing else { return }
      let word = offer.step == .editing ? field.word : offer.word
      guard !word.isEmpty else { return cancelEdit() }
      field.end()
      self.offer?.word = word
      self.offer?.step = .saving
      draw()
      onAnswer(.add(word))
    }

    private func draw() {
      guard let offer else { return }
      if spot != nil, !place() { leaveWord(atOnce: true) }
      guard spot != nil else { return pill.show(offer) }
      capsule.draw(offer)
      if !watch.isRunning { watch.start { [weak self] in self?.pointerMoved() } }
      pointerMoved()
    }

    /// False leaves the capsule where it was, because there is no room at the word.
    private func place() -> Bool {
      guard let offer, let spot else { return false }
      let middle = CGPoint(x: spot.word.midX, y: spot.word.midY)
      guard let display = displays().first(where: { $0.screen.frame.contains(middle) }),
        let place = CapsulePlace(at: spot, width: OfferLine(offer, in: .capsule).width, on: display.screen)
      else { return false }
      capsule.move(to: place)
      placeField()
      return true
    }

    /// The offered word's highlight as drawn now, in global screen points.
    var highlight: CGRect? { spot == nil ? pill.shownOffer?.highlight : capsule.highlight }

    private func placeField() {
      guard field.isOpen, let highlight else { return }
      field.place(over: highlight)
    }

    private func pillChanged() {
      guard let offer, spot == nil else { return }
      let shown = pill.shownOffer
      if shown == nil, offer.step == .editing { cancelEdit() }
      hover(shown?.isHovered ?? false)
    }

    func pointerMoved() {
      // A drag that crosses the capsule stays with the window it began in.
      guard watch.isRunning, NSEvent.pressedMouseButtons == 0 else { return }
      hover(capsule.takePointer(at: pointer()))
    }

    private func hover(_ isHovered: Bool) {
      guard isHovered != self.isHovered else { return }
      self.isHovered = isHovered
      if offer?.step == .offered || offer?.step == .editing { onAnswer(.hover(isHovered)) }
    }
  }
#endif
