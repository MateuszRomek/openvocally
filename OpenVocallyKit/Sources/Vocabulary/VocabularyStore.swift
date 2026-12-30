import DictationCore
import Foundation
import Observation
import VocabularyCore
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary")

/// The user's vocabulary: the only owner of the words and the only writer of their file. Every
/// change goes to the text step first and then to the file, in order, off the main actor.
@MainActor @Observable public final class VocabularyStore {
  public struct Word: Identifiable, Sendable, Equatable {
    public let id: UUID
    fileprivate(set) var entry: Vocabulary.Entry

    public var term: String { entry.term }
    public var soundsLike: [String] { entry.soundsLike }
    public var always: Bool { entry.always }

    fileprivate init(_ entry: Vocabulary.Entry) {
      id = UUID()
      self.entry = entry
    }
  }

  public enum State: Equatable {
    case loading
    case ready
    /// The file stays as it is, and the words cannot change until `startOver()`.
    case unreadable(VocabularyFile.ReadError)
  }

  /// What became of a spelling for a word.
  public enum Naming: Equatable {
    case done(Word.ID)
    /// Another word has it, in some case.
    case taken(Word.ID)
  }

  static let enabledKey = "vocabulary.enabled"

  public private(set) var state = State.loading
  /// Sorted by term.
  public private(set) var words: [Word] = []
  /// The last change is on disk.
  public private(set) var isSaved = true
  /// Nil when history has no transcript.
  public private(set) var lastDictation: LastDictation?

  public var isOn: Bool {
    didSet {
      guard isOn != oldValue else { return }
      defaults.set(isOn, forKey: Self.enabledKey)
      apply()
    }
  }

  public var fileURL: URL { file.url }

  @ObservationIgnored private let file: VocabularyFile
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let step: VocabularyStep
  @ObservationIgnored private var onDisk = Vocabulary()
  @ObservationIgnored private var needsApplying = false
  @ObservationIgnored private var applying: Task<Void, Never>?
  /// The look at how the last dictation reads after a change.
  @ObservationIgnored private(set) var reading: Task<Void, Never>?
  @ObservationIgnored private var listening: Task<Void, Never>?
  /// This run's last dictation, with what was heard. It is never written to disk.
  @ObservationIgnored private var corrected: CorrectedText?
  @ObservationIgnored private var newestTranscript: String?

  public convenience init(file: VocabularyFile, defaults: UserDefaults) {
    self.init(file: file, defaults: defaults, step: VocabularyStep())
  }

  init(file: VocabularyFile, defaults: UserDefaults, step: VocabularyStep) {
    self.file = file
    self.defaults = defaults
    self.step = step
    isOn = defaults.object(forKey: Self.enabledKey) == nil || defaults.bool(forKey: Self.enabledKey)
  }

  public nonisolated var processor: TextProcessor { step.processor }

  /// Launch, before the first dictation. Later calls read a file that could not be read again.
  public func load() async {
    if listening == nil {
      let dictations = step.dictations
      listening = Task { [weak self] in
        for await corrected in dictations { self?.didCorrect(corrected) }
      }
    }
    guard state != .ready else { return }
    do throws(VocabularyFile.ReadError) {
      let read = try await Self.read(file)
      // Another call may have been faster, and the words may have changed since.
      guard state != .ready else { return }
      onDisk = read
      words = onDisk.entries.map(Word.init)
      sort()
      state = .ready
    } catch {
      logger.error("Reading the vocabulary failed: \(String(describing: error), privacy: .public)")
      state = .unreadable(error)
    }
    await use()
  }

  /// Waits until every change made so far is on disk.
  public func finish() async {
    await applying?.value
  }

  // MARK: Words

  /// Nil when `text` has nothing to find a term by.
  @discardableResult public func add(_ text: String) -> Naming? {
    guard state == .ready, let term = Self.term(text) else { return nil }
    if let word = word(named: term) { return .taken(word.id) }
    return .done(insert(Word(Vocabulary.Entry(term: term))))
  }

  @discardableResult public func rename(_ id: Word.ID, to text: String) -> Naming? {
    guard let index = index(of: id), let term = Self.term(text) else { return nil }
    if let word = word(named: term), word.id != id { return .taken(word.id) }
    guard words[index].entry.term != term else { return .done(id) }
    words[index].entry.term = term
    sort()
    apply()
    return .done(id)
  }

  /// False when the spelling is too short to have an effect.
  @discardableResult public func addSpelling(_ text: String, to id: Word.ID) -> Bool {
    guard let index = index(of: id), let spelling = Self.spelling(text) else { return false }
    words[index].entry = words[index].entry.adding(spelling)
    apply()
    return true
  }

  public func removeSpelling(_ spelling: String, from id: Word.ID) {
    guard let index = index(of: id) else { return }
    words[index].entry.soundsLike.removeAll { $0 == spelling }
    apply()
  }

  public func setAlways(_ always: Bool, for id: Word.ID) {
    guard let index = index(of: id), words[index].always != always else { return }
    words[index].entry.always = always
    apply()
  }

  /// Returns the word, for `restore`.
  @discardableResult public func delete(_ id: Word.ID) -> Word? {
    guard let index = index(of: id) else { return nil }
    defer { apply() }
    return words.remove(at: index)
  }

  public func restore(_ word: Word) {
    guard state == .ready, self.word(named: word.term) == nil else { return }
    insert(word)
  }

  /// Keeps the unreadable file under another name and starts an empty vocabulary.
  public func startOver() async {
    guard case .unreadable = state else { return }
    do {
      try await Self.setAside(file)
      state = .ready
      isSaved = true
    } catch {
      logger.error(
        "Keeping the unreadable vocabulary failed: \(String(describing: error), privacy: .private)")
      isSaved = false
    }
  }

  /// Tries again after a save failed.
  public func save() { apply() }

  func word(named term: String) -> Word? {
    words.first { $0.term.lowercased() == term.lowercased() }
  }

  // MARK: Teaching

  /// The word that teaching makes: a new one, or the one that has the term with one more spelling.
  func entry(teaching heard: String, as term: String) -> Vocabulary.Entry {
    let entry = word(named: term)?.entry ?? Vocabulary.Entry(term: term)
    return Self.spelling(heard).map(entry.adding) ?? entry
  }

  func effect(of entry: Vocabulary.Entry, at place: Range<Int>, in heard: String) async -> TeachingEffect {
    await step.effect(of: entry, at: place, in: heard)
  }

  func teach(_ entry: Vocabulary.Entry) {
    guard state == .ready else { return }
    if let index = words.firstIndex(where: { $0.term == entry.term }) {
      guard words[index].entry != entry else { return }
      words[index].entry = entry
      apply()
    } else {
      insert(Word(entry))
    }
  }

  // MARK: The last dictation

  /// The newest transcript in history, or nil without one. Deleting it there hides it here.
  public func historyShows(_ newest: String?) {
    newestTranscript = newest
    showLastDictation()
  }

  private func didCorrect(_ corrected: CorrectedText) {
    self.corrected = corrected
    showLastDictation()
  }

  private func showLastDictation() {
    guard let newestTranscript else {
      lastDictation = nil
      return
    }
    let pasted =
      if let corrected, corrected.text == newestTranscript { corrected } else {
        CorrectedText(unchanged: newestTranscript)
      }
    guard pasted != lastDictation?.pasted else { return }
    lastDictation = LastDictation(pasted)
  }

  // MARK: Applying changes

  private func apply() {
    needsApplying = true
    guard applying == nil else { return }
    applying = Task {
      while needsApplying {
        needsApplying = false
        await use()
        await write()
      }
      applying = nil
      // On its own, so slow spelling dictionaries never hold up the next change or quitting.
      reading = Task { await readAgain() }
    }
  }

  private var vocabulary: Vocabulary { Vocabulary(entries: words.map(\.entry)) }

  private func use() async {
    await step.use(isOn ? vocabulary : Vocabulary())
  }

  private func write() async {
    let vocabulary = vocabulary
    guard state == .ready, vocabulary != onDisk || !isSaved else { return }
    do {
      try await Self.write(vocabulary, to: file)
      onDisk = vocabulary
      isSaved = true
    } catch {
      logger.error("Saving the vocabulary failed: \(String(describing: error), privacy: .private)")
      isSaved = false
    }
  }

  private func readAgain() async {
    guard let pasted = lastDictation?.pasted else { return }
    let asked = vocabulary
    let now = await step.reading(of: pasted.heard)
    guard lastDictation?.pasted == pasted, vocabulary == asked else { return }
    lastDictation = LastDictation(pasted, now: now)
  }

  @concurrent private nonisolated static func read(
    _ file: VocabularyFile
  ) async throws(VocabularyFile.ReadError) -> Vocabulary {
    try file.load()
  }

  @concurrent private nonisolated static func write(_ vocabulary: Vocabulary, to file: VocabularyFile)
    async throws
  {
    try file.save(vocabulary)
  }

  @concurrent private nonisolated static func setAside(_ file: VocabularyFile) async throws {
    try file.setAside()
  }

  @discardableResult private func insert(_ word: Word) -> Word.ID {
    words.append(word)
    sort()
    apply()
    return word.id
  }

  private func index(of id: Word.ID) -> Int? { words.firstIndex { $0.id == id } }

  private func sort() {
    words.sort { $0.term.localizedStandardCompare($1.term) == .orderedAscending }
  }

  static func term(_ text: String) -> String? {
    let term = oneLine(text)
    return VocabularyIndex.canUse(term: term) ? term : nil
  }

  private static func spelling(_ text: String) -> String? {
    let spelling = oneLine(text)
    return VocabularyIndex.canUse(spokenForm: spelling) ? spelling : nil
  }

  private static func oneLine(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}

/// The last dictation and how it reads with the vocabulary as it is now.
public struct LastDictation: Sendable, Equatable {
  let pasted: CorrectedText
  public let text: DictatedText
  /// The vocabulary has changed since, and would write the dictation another way.
  public let isNewReading: Bool

  init(_ pasted: CorrectedText, now: CorrectedText? = nil) {
    self.pasted = pasted
    let now = now ?? pasted
    text = DictatedText(now)
    isNewReading = now.text != pasted.text
  }
}

extension Vocabulary.Entry {
  /// Adds a spelling that is neither the term nor known yet.
  fileprivate func adding(_ spelling: String) -> Vocabulary.Entry {
    let known = [term] + soundsLike
    guard !known.contains(where: { $0.lowercased() == spelling.lowercased() }) else { return self }
    var entry = self
    entry.soundsLike.append(spelling)
    return entry
  }
}
