#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices
  import DictationCore
  import Foundation
  import Paste
  import Vocabulary
  import VocabularyCore

  /// What to draw.
  public enum OfferChange: Sendable, Wordless {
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
  actor EditLearner {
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
      /// The one element that is tried: what had the focus when the paste was made.
      var element: AXUIElement?
      var field: OpenField?
      var failures = 0
      var retryAt: HostTime?
      var wasReplaced = false
      /// Set while an offer shows at its word.
      var followAt: HostTime?
    }

    nonisolated let changes: AsyncStream<OfferChange>
    private let drawing: AsyncStream<OfferChange>.Continuation
    private nonisolated let thread = FieldThread()
    private nonisolated let apps: any OtherApps
    private let words: Words
    private let clock: Clock
    private var watch = EditWatch()
    private var watched: Watched?
    private var fieldObservation: (any Observation)?
    private var frontObservation: (any Observation)?
    /// The app of the last paste.
    private var target: RunningApp?
    private var waker = AppWaker()
    private var saving: Task<Void, Never>?
    private var events: [EditWatch.Event] = []
    private var isHandling = false
    private(set) var timer: (deadline: HostTime, task: Task<Void, Never>)?

    nonisolated var unownedExecutor: UnownedSerialExecutor { thread.asUnownedSerialExecutor() }

    init(vocabulary: VocabularyStore) {
      self.init(words: Words(vocabulary), apps: SystemApps(), clock: Clock())
    }

    init(words: Words, apps: any OtherApps, clock: Clock) {
      (changes, drawing) = AsyncStream.makeStream()
      self.words = words
      self.apps = apps
      self.clock = clock
    }

    /// A learner that was not stopped cleans up here.
    deinit {
      drawing.finish()
      timer?.task.cancel()
      thread.perform { [waker, apps, fieldObservation, frontObservation] in
        fieldObservation?.end()
        frontObservation?.end()
        waker.putBackAll(in: apps)
      }
      thread.end()
    }

    // MARK: The app

    /// A dictation started or ended. The start also wakes the app in front.
    nonisolated func dictation(isActive: Bool) {
      onThread { learner in
        learner.send(.dictation(isActive: isActive))
        guard isActive, let app = learner.apps.front, Self.isRead(app) else { return }
        learner.waker.wake(app, in: learner.apps, at: learner.clock.now())
        learner.schedule()
      }
    }

    /// Call right after the paste, while `target` is in front.
    nonisolated func pasted(_ text: String, into target: TargetApp?) {
      guard let target, let app = apps.front, app.bundleIdentifier == target.bundleIdentifier,
        Self.isRead(app)
      else { return }
      onThread { learner in
        learner.target = app
        learner.send(.pasted(text))
      }
    }

    /// Stops reading, puts the woken apps back and waits until the accepted words are saved. Every later call
    /// does nothing. The thread ends with the learner.
    func stop() async {
      send(.turnedOff)
      waker.putBackAll(in: apps)
      waker = AppWaker()
      schedule()
      drawing.finish()
      await saving?.value
    }

    /// Terminals, and the editors that host them, show a whole session or file in their field.
    private static func isRead(_ app: RunningApp) -> Bool {
      app.process != getpid() && PasteTarget(bundleIdentifier: app.bundleIdentifier) != .path
    }

    /// Does nothing after `stop`, also when it was called before.
    private nonisolated func onThread(_ work: @escaping @Sendable (isolated EditLearner) -> Void) {
      thread.perform {
        self.assumeIsolated { learner in
          if !learner.watch.isOff { work(learner) }
        }
      }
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
        do throws(ReadFailure) {
          send(.located(id, try watched?.field?.spot(of: word, in: text)))
        } catch .busy where watched?.followAt != nil {
          // The offer stays where it is, and its place is asked for again at the next tick.
        } catch {
          send(.located(id, nil))
        }
      case .show(let offer, at: let spot):
        watched?.followAt = spot.map { _ in clock.now().advanced(by: Self.follow) }
        let id = offer.id
        drawing.yield(
          .show(word: offer.word.term, heardAs: offer.heard, at: spot) { [weak self] answer in
            self?.onThread { $0.send(.answer(id, answer)) }
          })
      case .move(let spot): drawing.yield(.move(to: spot))
      case .save(let offer, as: let word):
        saving = Task { [saving] in
          send(.saved(offer.id, await words.save(offer, word)))
          await saving?.value
        }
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
        let task = Task { [weak self, clock] in
          await clock.sleepUntil(deadline)
          if !Task.isCancelled { await self?.tick() }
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
      frontObservation = apps.observeFront { [weak self] process in
        guard process != target.process, process != getpid() else { return }
        self?.onThread { $0.left(id) }
      }
      watched = Watched(id: id, app: target)
      find()
    }

    private func close() {
      unobserve()
      frontObservation?.end()
      frontObservation = nil
      watched = nil
    }

    private func unobserve() {
      fieldObservation?.end()
      fieldObservation = nil
    }

    private func left(_ id: RequestID) {
      if watched?.id == id { send(.appLeft) }
    }

    /// Takes the field with the focus. An app that answers late or still wakes up names it later, and then the
    /// first one that it names counts. Safari wakes up at the first question.
    private func find() {
      guard let app = watched?.app else { return }
      do throws(ReadFailure) {
        if watched?.element == nil { watched?.element = try apps.focused(in: app) }
        guard let element = watched?.element else { throw .busy }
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
      unobserve()
      fieldObservation = observation
      watched?.element = element
      watched?.field = field
    }

    private func changed(_ change: FieldChange, in id: RequestID) {
      guard let watched, watched.id == id, watched.field != nil else { return }
      switch change {
      case .edited: read()
      case .destroyed: replace()
      case .focusMoved:
        let isHere = try? apps.focused(in: watched.app) == watched.element
        if isHere == false { send(.focusLeft(id)) }
      }
    }

    private func read() {
      guard let watched, let field = watched.field else { return }
      do throws(ReadFailure) {
        let text = try field.read()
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
      guard let watched, !watched.wasReplaced, let edit = watch.edit, edit.sent == nil,
        let element = try? apps.focused(in: watched.app), element != watched.element,
        let field = try? OpenField(element, in: apps), let text = try? field.read(),
        text.holdsMost(of: edit.text), (try? take(element)) != nil
      else { return lose() }
      self.watched?.wasReplaced = true
      read()
    }

    private func lose() {
      guard let id = watched?.id else { return }
      unobserve()
      watched?.field = nil
      watched?.retryAt = nil
      send(.lost(id))
    }
  }

  extension EditLearner.Words {
    /// The dictionaries remember every word they are asked, and these are words of the field. So the learner
    /// has its own, which go with it.
    init(_ vocabulary: VocabularyStore) {
      let step = VocabularyStep()
      self.init(
        judge: { judgement in
          await vocabulary.learnedWords(
            field: judgement.pasted.string, paste: judgement.paste, edited: judgement.edited.string, by: step)
        },
        save: { offer, word in
          await vocabulary.save(
            offer.word.range, in: offer.judgement.pasted.string, as: word, written: offer.word.written,
            isBaseCertain: offer.isBaseCertain(as: word), by: step) != nil
        })
    }
  }
#endif
