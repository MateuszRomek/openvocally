#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Synchronization
  import Vocabulary

  /// Has an `EditLearner` while the person wants one and macOS allows it. Otherwise nothing of it exists.
  @MainActor public final class LearnerSwitch {
    /// Draws the offers of one learner, and goes with it.
    public typealias Screen = @MainActor (OfferChange) -> Void

    /// The switch in Settings.
    public var isOn = false { didSet { update() } }
    /// Accessibility, which the person can give and take back while the app runs.
    public var isAllowed = false { didSet { update() } }

    private let makeLearner: @MainActor () -> EditLearner
    private let makeScreen: @MainActor () -> Screen
    /// Not on the main actor, because a paste never waits for it.
    private nonisolated let learner = Mutex<EditLearner?>(nil)
    private var running: (screen: Screen, drawing: Task<Void, Never>)?
    private var stopping: Task<Void, Never>?
    private var isDictating = false

    public convenience init(vocabulary: VocabularyStore, screen: @escaping @MainActor () -> Screen) {
      self.init(learner: { EditLearner(vocabulary: vocabulary) }, screen: screen)
    }

    init(learner: @escaping @MainActor () -> EditLearner, screen: @escaping @MainActor () -> Screen) {
      makeLearner = learner
      makeScreen = screen
    }

    /// Every phase that the pill shows.
    public func dictation(_ phase: DictationPhase) {
      let isDictating = phase != .idle
      guard isDictating != self.isDictating else { return }
      self.isDictating = isDictating
      learner.withLock { $0 }?.dictation(isActive: isDictating)
    }

    /// Call once the dictated `text` is in `target`.
    public nonisolated func pasted(_ text: String, into target: TargetApp?) {
      learner.withLock { $0 }?.pasted(text, into: target)
    }

    /// Turns it off, and returns once every woken app is put back.
    public func stop() async {
      isOn = false
      await stopping?.value
    }

    private func update() {
      let isWanted = isOn && isAllowed
      guard isWanted != (running != nil) else { return }
      if isWanted { begin() } else { end() }
    }

    private func begin() {
      let learner = makeLearner()
      let screen = makeScreen()
      self.learner.withLock { $0 = learner }
      let drawing = Task { [changes = learner.changes] in
        for await change in changes where !Task.isCancelled { screen(change) }
      }
      running = (screen, drawing)
      if isDictating { learner.dictation(isActive: true) }
    }

    /// The offer goes at once. The learner may have to wait for an app that hangs.
    private func end() {
      running?.drawing.cancel()
      running?.screen(.hide(atOnce: true))
      running = nil
      guard let learner = learner.withLock({ $0.take() }) else { return }
      stopping = Task { [stopping] in
        await learner.stop()
        await stopping?.value
      }
    }
  }
#endif
