#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices
  import DictationCore
  import Foundation
  import Paste
  import Vocabulary
  import VocabularyCore

  /// What to draw.
  public enum OfferChange: Sendable {
    /// Without a spot the offer goes to the pill. `answer` takes what the person does with this one offer.
    case show(
      word: String, heardAs: String, at: WordSpot?, answer: @Sendable (WordOfferAnswer) -> Void)
    case move(to: WordSpot)
    /// The word is saved.
    case check
    case hide(atOnce: Bool)
  }

  /// Follows the field that a dictation was pasted into, and offers the words that the person fixes there.
  ///
  /// It reads nothing before `pasted`, and ends 2 minutes after the last change in the pasted text. All of it
  /// runs on one thread, which sleeps in between.
  public actor EditLearner {
    /// An app that is being woken has no field yet.
    static let openRetry: Duration = .milliseconds(200)
    static let readRetry: Duration = .milliseconds(100)
    /// The field of an app that hangs is given up after this many tries.
    static let mostTries = 10
    /// How often the place of the word is asked for while its offer shows. No app tells of its scrolling.
    static let follow: Duration = .milliseconds(100)

    struct Words: Sendable {
      var judge: @Sendable (Judgement) async -> [LearnedWord]
      var save: @Sendable (Offer, String) async -> Bool
    }

    struct Clock: Sendable {
      var now: @Sendable () -> HostTime = { .now() }
      var sleepUntil: @Sendable (HostTime) async -> Void = { deadline in
        try? await Task.sleep(for: max(deadline.duration(since: .now()), .zero))
      }
    }

    private struct Watched {
      let id: RequestID
      let app: RunningApp
      let front: any Observation
      var field: OpenField?
      var observation: (any Observation)?
      var text: FieldText?
      var failures = 0
      var retryAt: HostTime?
      var wasReplaced = false
      /// Set while an offer shows at its word.
      var followAt: HostTime?
    }

    public nonisolated let changes: AsyncStream<OfferChange>
    private let drawing: AsyncStream<OfferChange>.Continuation
    private nonisolated let thread = FieldThread()
    private nonisolated let apps: any OtherApps
    private let words: Words
    private let clock: Clock
    private var watch = EditWatch()
    private var watched: Watched?
    /// The app of the last paste.
    private var target: RunningApp?
    private var waker = AppWaker()
    private var events: [EditWatch.Event] = []
    private var isHandling = false
    private var timer: (deadline: HostTime, task: Task<Void, Never>)?

    public nonisolated var unownedExecutor: UnownedSerialExecutor { thread.asUnownedSerialExecutor() }

    public init(vocabulary: VocabularyStore) {
      self.init(words: Words(vocabulary), apps: SystemApps(), clock: Clock())
    }

    init(words: Words, apps: any OtherApps, clock: Clock) {
      (changes, drawing) = AsyncStream.makeStream()
      self.words = words
      self.apps = apps
      self.clock = clock
    }

    deinit { thread.end() }

    // MARK: The app

    /// A dictation started or ended. The start also wakes the app in front.
    public nonisolated func dictation(isActive: Bool) {
      onThread { learner in
        learner.send(.dictation(isActive: isActive))
        guard isActive, let app = learner.apps.front, Self.isRead(app) else { return }
        learner.waker.wake(app, in: learner.apps, at: learner.clock.now())
        learner.schedule()
      }
    }

    /// Call right after the paste, while `target` is in front.
    public nonisolated func pasted(_ text: String, into target: TargetApp?) {
      guard let target, let app = apps.front, app.bundleIdentifier == target.bundleIdentifier,
        Self.isRead(app)
      else { return }
      onThread { learner in
        learner.target = app
        learner.send(.pasted(text))
      }
    }

    /// Stops reading, puts the woken apps back and ends the thread. Nothing comes after it. An accepted word is
    /// still saved.
    public nonisolated func stop() async {
      await withCheckedContinuation { done in
        let isRunning = onThread { learner in
          learner.end()
          done.resume()
        }
        if !isRunning { done.resume() }
      }
    }

    /// Terminals, and the editors that host them, show a whole session or file in their field.
    private static func isRead(_ app: RunningApp) -> Bool {
      app.process != getpid() && PasteTarget(bundleIdentifier: app.bundleIdentifier) != .path
    }

    @discardableResult
    private nonisolated func onThread(
      _ work: @escaping @Sendable (isolated EditLearner) -> Void
    ) -> Bool {
      thread.perform { self.assumeIsolated(work) }
    }

    private func end() {
      send(.turnedOff)
      waker.putBackAll(in: apps)
      schedule()
      drawing.finish()
      thread.end()
    }

    // MARK: The loop

    private func send(_ event: EditWatch.Event) {
      events.append(event)
      guard !isHandling else { return }
      isHandling = true
      while !events.isEmpty {
        for effect in watch.handle(events.removeFirst(), at: clock.now()) { perform(effect) }
      }
      isHandling = false
      schedule()
    }

    private func perform(_ effect: EditWatch.Effect) {
      switch effect {
      case .open(let id): open(id)
      case .close: close()
      case .judge(let judgement):
        Task { send(.judged(judgement, await words.judge(judgement))) }
      case .locate(let id, let word, in: let text):
        send(.located(id, watched?.field?.spot(of: word, in: text)))
      case .show(let offer, at: let spot):
        watched?.followAt = spot.map { _ in clock.now().advanced(by: Self.follow) }
        let id = offer.id
        drawing.yield(
          .show(word: offer.word.term, heardAs: offer.heard, at: spot) { [weak self] answer in
            self?.onThread { $0.send(.answer(id, answer)) }
          })
      case .move(let spot): drawing.yield(.move(to: spot))
      case .save(let offer, as: let word):
        Task { send(.saved(offer.id, await words.save(offer, word))) }
      case .check:
        watched?.followAt = nil
        drawing.yield(.check)
      case .hide(let atOnce):
        watched?.followAt = nil
        drawing.yield(.hide(atOnce: atOnce))
      }
    }

    /// Sleeps until something is due. With nothing due there is no timer.
    private func schedule() {
      let deadline = [watch.nextDeadline, watched?.retryAt, watched?.followAt, waker.nextDeadline]
        .compactMap(\.self).min()
      guard deadline != timer?.deadline else { return }
      timer?.task.cancel()
      timer = deadline.map { deadline in
        let task = Task {
          await clock.sleepUntil(deadline)
          if !Task.isCancelled { tick() }
        }
        return (deadline, task)
      }
    }

    private func tick() {
      timer = nil
      let now = clock.now()
      waker.putBackRested(in: apps, at: now)
      if let at = watched?.retryAt, at <= now {
        watched?.retryAt = nil
        if watched?.field == nil { find() } else { read() }
      }
      if let watched, let at = watched.followAt, at <= now {
        self.watched?.followAt = now.advanced(by: Self.follow)
        send(.scrolled(watched.id))
      }
      send(.tick)
    }

    // MARK: The field

    private func open(_ id: RequestID) {
      close()
      guard let target else { return }
      let front = apps.observeFront { [weak self] process in
        guard process != target.process, process != getpid() else { return }
        self?.onThread { $0.left(id) }
      }
      watched = Watched(id: id, app: target, front: front)
      find()
    }

    private func close() {
      watched?.observation?.end()
      watched?.front.end()
      watched = nil
    }

    private func left(_ id: RequestID) {
      if watched?.id == id { send(.appLeft) }
    }

    /// Takes the field with the focus.
    private func find() {
      guard let app = watched?.app else { return }
      do throws(ReadFailure) {
        guard let element = try apps.focused(in: app) else { throw .busy }
        try take(element)
        read()
      } catch .busy {
        retry(after: Self.openRetry)
      } catch {
        lose()
      }
    }

    private func take(_ element: AXUIElement) throws(ReadFailure) {
      guard let id = watched?.id, let app = watched?.app else { return }
      let field = try OpenField(element, in: apps)
      let observation = apps.observe(element, in: app) { [weak self] change in
        self?.onThread { $0.changed(change, in: id) }
      }
      guard let observation else { throw .refused }
      watched?.observation?.end()
      watched?.observation = observation
      watched?.field = field
    }

    private func changed(_ change: FieldChange, in id: RequestID) {
      guard let watched, watched.id == id, let field = watched.field else { return }
      switch change {
      case .edited: read()
      case .destroyed: replace()
      case .focusMoved:
        let focused = try? apps.focused(in: watched.app)
        if focused != field.element { send(.focusLeft(id)) }
      }
    }

    private func read() {
      guard let watched, let field = watched.field else { return }
      do throws(ReadFailure) {
        let text = try field.read()
        self.watched?.text = text
        self.watched?.failures = 0
        send(.read(watched.id, text))
      } catch .busy where watched.failures < Self.mostTries {
        self.watched?.failures += 1
        retry(after: Self.readRetry)
      } catch .gone {
        replace()
      } catch {
        lose()
      }
    }

    private func retry(after wait: Duration) {
      watched?.retryAt = clock.now().advanced(by: wait)
      schedule()
    }

    /// The app may have put a new field in place of a dead one. Reads one other field, once.
    private func replace() {
      guard let watched, !watched.wasReplaced, let old = watched.text,
        let element = try? apps.focused(in: watched.app), element != watched.field?.element,
        let field = try? OpenField(element, in: apps), let text = try? field.read(), text.holdsMost(of: old),
        (try? take(element)) != nil
      else { return lose() }
      self.watched?.wasReplaced = true
      read()
    }

    private func lose() {
      guard let id = watched?.id else { return }
      watched?.observation?.end()
      watched?.observation = nil
      watched?.field = nil
      watched?.text = nil
      watched?.retryAt = nil
      send(.lost(id))
    }
  }

  extension EditLearner.Words {
    init(_ vocabulary: VocabularyStore) {
      self.init(
        judge: { judgement in
          await vocabulary.learnedWords(
            field: judgement.pasted.string, paste: judgement.paste, edited: judgement.edited.string)
        },
        save: { offer, word in
          await vocabulary.save(
            offer.word.range, in: offer.judgement.pasted.string, as: word, written: offer.word.written,
            isBaseCertain: offer.isBaseCertain(as: word)) != nil
        })
    }
  }
#endif
