#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices
  import DictationCore
  import Foundation
  import Synchronization
  import Testing
  import VocabularyCore

  @testable import EditLearning
  @testable import Vocabulary

  /// Other apps with fields that the test writes in. It keeps every question that it is asked.
  final class FakeApps: OtherApps {
    struct Field {
      var text = ""
      var caret = 0
      var subrole: String?
      /// What the app says when there is no subrole.
      var subroleFailure = ReadFailure.missing
      var takesText = true
      /// What the app says instead of the length of `text`.
      var length: Int?
      /// The texts of the pieces inside, as a rich editor has them.
      var pieces: [String] = []
      /// Whether the field itself says where its words are.
      var saysPlaces = true
      var answersWhole = false
      var origin = CGPoint(x: 100, y: 200)
      var frame = CGRect(x: 100, y: 200, width: 600, height: 40)
      var failure: ReadFailure?
      var pieceFailure: ReadFailure?
      /// How long each answer about a piece takes.
      var pieceDelay: TimeInterval = 0
    }

    struct Question: Equatable {
      let field: Int
      var piece: Int?
      let name: String
    }

    private struct Observer {
      let id: Int
      let field: Int
      let onChange: @Sendable (FieldChange) -> Void
    }

    private struct State {
      var front: RunningApp?
      var running: [pid_t: RunningApp] = [:]
      var isVoiceOverOn = false
      var isSecureInputOn = false
      var chromium: Set<pid_t> = []
      var enhanced: [pid_t: Bool] = [:]
      var enhancedSets: [pid_t: [Bool]] = [:]
      var focused: [pid_t: Int] = [:]
      var focusFailure: ReadFailure?
      var fields: [Int: Field] = [:]
      var questions: [Question] = []
      var appQuestions = 0
      var observers: [Observer] = []
      var frontObservers: [Int: @Sendable (pid_t) -> Void] = [:]
      var nextID = 0
    }

    /// A character is this wide and a line this high.
    static let letter = CGSize(width: 10, height: 16)
    static let chat = RunningApp(process: 900_001, bundleIdentifier: "com.example.chat", bundle: nil)
    static let mail = RunningApp(process: 900_002, bundleIdentifier: "com.example.mail", bundle: nil)

    private let state = Mutex(State())

    init() {
      state.withLock { $0.front = Self.chat }
      run(Self.chat)
      run(Self.mail)
    }

    // MARK: What the test does

    subscript(field: Int) -> Field {
      get { state.withLock { $0.fields[field] ?? Field() } }
      set { state.withLock { $0.fields[field] = newValue } }
    }

    func focus(_ field: Int?, in app: RunningApp = chat) {
      let observers = state.withLock { state in
        state.focused[app.process] = field
        return state.observers
      }
      for observer in observers { observer.onChange(.focusMoved) }
    }

    /// Writes `text` and tells of it, as an app does after a key.
    func write(_ text: String, caretAfter word: String? = nil, in field: Int = 1) {
      self[field].text = text
      let caret = word.flatMap { text.range(of: $0)?.upperBound } ?? text.endIndex
      self[field].caret = NSRange(caret..., in: text).location
      tell(.edited, of: field)
    }

    func tell(_ change: FieldChange, of field: Int = 1) {
      for observer in state.withLock({ $0.observers }) where observer.field == field {
        observer.onChange(change)
      }
    }

    func run(_ app: RunningApp) { state.withLock { $0.running[app.process] = app } }

    func bringToFront(_ app: RunningApp) {
      let observers = state.withLock { state in
        state.front = app
        return state.frontObservers.values
      }
      for onChange in observers { onChange(app.process) }
    }

    /// The elements of the app die with it.
    func quit(_ app: RunningApp = chat, next: RunningApp = mail) {
      state.withLock { state in
        state.focused[app.process] = nil
        for id in state.fields.keys { state.fields[id]?.failure = .gone }
      }
      bringToFront(next)
    }

    func makeChromium(_ app: RunningApp = chat, isOn: Bool = false) {
      state.withLock { state in
        state.chromium.insert(app.process)
        state.enhanced[app.process] = isOn
      }
    }

    func setVoiceOver(_ isOn: Bool) { state.withLock { $0.isVoiceOverOn = isOn } }
    func setSecureInput(_ isOn: Bool) { state.withLock { $0.isSecureInputOn = isOn } }
    func failFocus(_ failure: ReadFailure?) { state.withLock { $0.focusFailure = failure } }

    // MARK: What the test sees

    var questions: [Question] { state.withLock { $0.questions } }
    /// Questions to an app and not to a field of it.
    var appQuestions: Int { state.withLock { $0.appQuestions } }
    var observers: Int { state.withLock { $0.observers.count + $0.frontObservers.count } }
    var observedFields: [Int] { state.withLock { $0.observers.map(\.field) } }
    func isEnhanced(_ app: RunningApp = chat) -> Bool? { state.withLock { $0.enhanced[app.process] } }
    func enhancedSets(_ app: RunningApp = chat) -> [Bool] {
      state.withLock { $0.enhancedSets[app.process] ?? [] }
    }

    /// How often a text of the field was asked for, whole or in part.
    func textReads(of field: Int = 1) -> Int {
      let names = [kAXValueAttribute, kAXSelectedTextAttribute, kAXStringForRangeParameterizedAttribute]
      return questions.count { $0.field == field && names.contains($0.name) }
    }

    // MARK: OtherApps

    var front: RunningApp? { state.withLock { $0.front } }
    func app(_ process: pid_t) -> RunningApp? { state.withLock { $0.running[process] } }
    var isVoiceOverOn: Bool { state.withLock { $0.isVoiceOverOn } }
    var isSecureInputOn: Bool { state.withLock { $0.isSecureInputOn } }
    func isBuiltOnChromium(_ app: RunningApp) -> Bool { state.withLock { $0.chromium.contains(app.process) } }

    /// Elements differ by their process, so a field is the element of an app that does not exist.
    static func element(_ field: Int, piece: Int? = nil) -> AXUIElement {
      AXUIElementCreateApplication(pid_t(800_000 + field * 100 + (piece ?? 99)))
    }

    private static func place(of element: AXUIElement) -> (field: Int, piece: Int?)? {
      var process: pid_t = 0
      AXUIElementGetPid(element, &process)
      guard (800_000..<900_000).contains(process) else { return nil }
      let rest = Int(process) - 800_000
      return (rest / 100, rest % 100 == 99 ? nil : rest % 100)
    }

    func value(_ name: String, of element: AXUIElement) throws(ReadFailure) -> CFTypeRef {
      guard let (id, piece) = Self.place(of: element) else { return try appValue(name, of: element) }
      let field = try ask(id, piece, name)
      switch (name, piece) {
      case (kAXSubroleAttribute, nil):
        guard let subrole = field.subrole else { throw field.subroleFailure }
        return subrole as CFString
      case (kAXNumberOfCharactersAttribute, nil): return (field.length ?? field.text.utf16.count) as CFNumber
      case (kAXValueAttribute, nil): return field.text as CFString
      case (kAXSelectedTextRangeAttribute, nil):
        var range = CFRange(location: field.caret, length: 0)
        return try Self.some(AXValueCreate(.cfRange, &range))
      case (kAXPositionAttribute, nil):
        var origin = field.frame.origin
        return try Self.some(AXValueCreate(.cgPoint, &origin))
      case (kAXSizeAttribute, nil):
        var size = field.frame.size
        return try Self.some(AXValueCreate(.cgSize, &size))
      case (kAXChildrenAttribute, nil):
        return field.pieces.indices.map { Self.element(id, piece: $0) } as CFArray
      case (kAXRoleAttribute, nil): return kAXTextAreaRole as CFString
      case (kAXRoleAttribute, _): return kAXStaticTextRole as CFString
      case (kAXValueAttribute, let piece?): return field.pieces[piece] as CFString
      default: throw .refused
      }
    }

    private func appValue(_ name: String, of element: AXUIElement) throws(ReadFailure) -> CFTypeRef {
      var process: pid_t = 0
      AXUIElementGetPid(element, &process)
      let (failure, focused, isEnhanced) = state.withLock { state in
        state.appQuestions += 1
        let isAsleep = state.chromium.contains(process) && state.enhanced[process] != true
        return (state.focusFailure, isAsleep ? nil : state.focused[process], state.enhanced[process])
      }
      switch name {
      case kAXFocusedUIElementAttribute:
        if let failure { throw failure }
        return try Self.some(focused.map { Self.element($0) })
      case AppWaker.attribute: return try Self.some(isEnhanced.map { $0 as CFBoolean })
      default: throw .refused
      }
    }

    /// Each piece is a line of its own.
    func value(_ name: String, at range: NSRange, of element: AXUIElement) throws(ReadFailure) -> CFTypeRef {
      guard let (id, piece) = Self.place(of: element) else { throw .refused }
      let field = try ask(id, piece, name)
      let text = piece.map { field.pieces[$0] } ?? field.text
      guard let place = Range(range, in: text) else { throw .refused }
      switch name {
      case kAXStringForRangeParameterizedAttribute: return String(text[place]) as CFString
      case kAXBoundsForRangeParameterizedAttribute:
        var rect = CGRect(
          x: field.origin.x + Self.letter.width * CGFloat(range.location),
          y: field.origin.y + Self.letter.height * CGFloat(piece ?? 0),
          width: Self.letter.width * CGFloat(range.length), height: Self.letter.height)
        if piece == nil, !field.saysPlaces { rect = .zero }
        if field.answersWhole { rect = field.frame }
        return try Self.some(AXValueCreate(.cgRect, &rect))
      default: throw .refused
      }
    }

    func isSettable(_ name: String, of element: AXUIElement) throws(ReadFailure) -> Bool {
      guard let (id, _) = Self.place(of: element) else { throw .refused }
      return try ask(id, nil, "is \(name) settable").takesText
    }

    func set(_ name: String, to isOn: Bool, of element: AXUIElement) {
      var process: pid_t = 0
      AXUIElementGetPid(element, &process)
      state.withLock { state in
        state.enhanced[process] = isOn
        state.enhancedSets[process, default: []].append(isOn)
      }
    }

    private func ask(_ field: Int, _ piece: Int?, _ name: String) throws(ReadFailure) -> Field {
      let found = state.withLock { state in
        state.questions.append(Question(field: field, piece: piece, name: name))
        return state.fields[field]
      }
      guard let found else { throw .gone }
      if piece != nil, found.pieceDelay > 0 { Thread.sleep(forTimeInterval: found.pieceDelay) }
      if let failure = piece == nil ? found.failure : found.pieceFailure { throw failure }
      return found
    }

    private static func some<Value: AnyObject>(_ value: Value?) throws(ReadFailure) -> CFTypeRef {
      guard let value else { throw .missing }
      return value
    }

    private final class Registration: Observation {
      private let onEnd: @Sendable () -> Void
      init(onEnd: @escaping @Sendable () -> Void) { self.onEnd = onEnd }
      func end() { onEnd() }
    }

    func observe(
      _ element: AXUIElement, in app: RunningApp, onChange: @escaping @Sendable (FieldChange) -> Void
    ) -> (any Observation)? {
      guard let (field, _) = Self.place(of: element) else { return nil }
      let id = state.withLock { state in
        state.nextID += 1
        state.observers.append(Observer(id: state.nextID, field: field, onChange: onChange))
        return state.nextID
      }
      return Registration { [self] in state.withLock { $0.observers.removeAll { $0.id == id } } }
    }

    func observeFront(onChange: @escaping @Sendable (pid_t) -> Void) -> any Observation {
      let id = state.withLock { state in
        state.nextID += 1
        state.frontObservers[state.nextID] = onChange
        return state.nextID
      }
      return Registration { [self] in state.withLock { $0.frontObservers[id] = nil } }
    }
  }

  /// Time that moves only when the test moves it.
  final class FakeClock: Sendable {
    private struct State {
      var now = HostTime(nanoseconds: 1_000_000_000_000)
      var nextID = 0
      var sleepers: [Int: (deadline: HostTime, waiter: CheckedContinuation<Void, Never>)] = [:]
    }

    private let state = Mutex(State())

    var now: HostTime { state.withLock { $0.now } }
    /// How many tasks wait for the time.
    var sleepers: Int { state.withLock { $0.sleepers.count } }

    func sleep(until deadline: HostTime) async {
      let id = state.withLock { state in
        state.nextID += 1
        return state.nextID
      }
      await withTaskCancellationHandler {
        await withCheckedContinuation { waiter in
          let isDue = state.withLock { state in
            if Task.isCancelled || deadline <= state.now { return true }
            state.sleepers[id] = (deadline, waiter)
            return false
          }
          if isDue { waiter.resume() }
        }
      } onCancel: {
        state.withLock { $0.sleepers.removeValue(forKey: id) }?.waiter.resume()
      }
    }

    func advance(by duration: Duration) {
      let due = state.withLock { state in
        state.now = state.now.advanced(by: duration)
        let due = state.sleepers.filter { [now = state.now] in $0.value.deadline <= now }
        for id in due.keys { state.sleepers[id] = nil }
        return due.values.map(\.waiter)
      }
      for waiter in due { waiter.resume() }
    }
  }

  /// The dictionaries of the app. Keeps the texts that it is asked about, and knows no word.
  final class AskedWords: WordDictionary {
    private let asked = Mutex<[String]>([])
    private let delay: Duration

    init(delay: Duration = .zero) { self.delay = delay }

    var texts: [String] { asked.withLock { $0 } }

    func ordinary(
      among questions: Set<WordQuestion>, in text: String, patience: Duration
    ) async -> Set<WordQuestion> {
      asked.withLock { $0 += [text] + questions.map(\.word) }
      try? await Task.sleep(for: delay)
      return []
    }
  }

  /// An `EditLearner` in a chat app whose field 1 has the focus, with a real vocabulary.
  @MainActor final class LearnerRig {
    static let pasted = WatchRig.pasted
    static let fixed = WatchRig.fixed

    let apps = FakeApps()
    let clock = FakeClock()
    let vocabulary: VocabularyStore
    private(set) var learner: EditLearner?
    /// What was drawn, in words.
    private(set) var drawn: [String] = []
    private(set) var answer: (@Sendable (WordOfferAnswer) -> Void)?
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    /// `learns` false leaves the learner to a `LearnerSwitch`.
    init(asking dictionary: AskedWords = AskedWords(), learns: Bool = true) async {
      vocabulary = VocabularyStore(
        file: VocabularyFile(folder: folder), step: VocabularyStep(dictionary: dictionary))
      await vocabulary.load()
      apps[1] = FakeApps.Field()
      apps.focus(1)
      guard learns else { return }
      Task { [weak self, changes = makeLearner().changes] in
        for await change in changes { self?.draw(change) }
        self?.drawn.append("the end")
      }
    }

    func makeLearner() -> EditLearner {
      let learner = EditLearner(
        words: EditLearner.Words(vocabulary), apps: apps,
        clock: EditLearner.Clock(
          now: { [clock] in clock.now }, sleepUntil: { [clock] in await clock.sleep(until: $0) }))
      self.learner = learner
      return learner
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func draw(_ change: OfferChange) {
      switch change {
      case .show(let word, heardAs: let heard, at: let spot, let answer):
        self.answer = answer
        drawn.append("\(heard) > \(word) \(spot == nil ? "in the pill" : "at \(Int(spot!.word.minX))")")
      case .move(to: let spot): drawn.append("move to \(Int(spot.word.minX))")
      case .check: drawn.append("check")
      case .hide(let atOnce): drawn.append(atOnce ? "hide at once" : "hide")
      }
    }

    /// Runs `body` on the learner's thread, as the calls of Accessibility do.
    func onThread(_ body: @escaping @Sendable (FakeApps) -> Void) async {
      await learner?.run { [apps] in body(apps) }
    }

    /// Waits until the learner has done all it was sent.
    func settle() async { await onThread { _ in } }

    func write(_ text: String, caretAfter word: String? = nil, in field: Int = 1) async {
      apps.write(text, caretAfter: word, in: field)
      await settle()
    }

    /// Dictates `text` into field 1.
    func paste(_ text: String = pasted, into app: RunningApp = FakeApps.chat) async {
      learner?.dictation(isActive: true)
      apps.write(apps[1].text + text)
      learner?.pasted(text, into: TargetApp(name: nil, bundleIdentifier: app.bundleIdentifier))
      learner?.dictation(isActive: false)
      await settle()
    }

    /// Moves the time in steps, so that each timer set on the way runs too.
    func wait(_ duration: Duration, step: Duration = .milliseconds(100)) async {
      var left = duration
      while left > .zero {
        clock.advance(by: min(step, left))
        left -= step
        await settle()
        while let deadline = await learner?.timer?.deadline, deadline <= clock.now {
          await Task.yield()
        }
      }
    }

    /// Says whether it happened, so that a loop can end at the first time that it did not.
    @discardableResult func eventually(
      _ isTrue: () async -> Bool, _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation
    ) async -> Bool {
      let end = ContinuousClock.now.advanced(by: .seconds(10))
      while await !isTrue() {
        guard ContinuousClock.now < end else {
          Issue.record(comment ?? "It never happened. Drawn: \(drawn)", sourceLocation: sourceLocation)
          return false
        }
        try? await Task.sleep(for: .milliseconds(5))
      }
      return true
    }

    /// The offer of Vercel shows at the word.
    static func offering(inChromium: Bool = false, asking dictionary: AskedWords = AskedWords()) async
      -> LearnerRig
    {
      let rig = await LearnerRig(asking: dictionary)
      if inChromium { rig.apps.makeChromium() }
      await rig.paste()
      await rig.write(fixed, caretAfter: "Vercel")
      await rig.wait(.seconds(1))
      await rig.eventually { rig.drawn == ["wersel > Vercel at 240"] }
      return rig
    }

    func stop() async { await learner?.stop() }
    func release() { learner = nil }
  }

  extension EditLearner {
    fileprivate func run(_ body: @Sendable () -> Void) { body() }
  }
#endif
