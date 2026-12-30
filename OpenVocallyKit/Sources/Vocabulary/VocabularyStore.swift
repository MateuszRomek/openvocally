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
    /// Whether `form`, a spelling or the term itself, replaces an ordinary word too.
    public func isAlways(_ form: String) -> Bool { entry.isAlways(form) }

    fileprivate init(_ entry: Vocabulary.Entry) {
      id = UUID()
      self.entry = entry
    }

    fileprivate func isNamed(_ term: String) -> Bool { self.term.lowercased() == term.lowercased() }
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

  public private(set) var state = State.loading
  /// Sorted by term.
  public private(set) var words: [Word] = []
  /// The last change is on disk, or the unreadable file could be set aside.
  public private(set) var isSaved = true

  public var fileURL: URL { file.url }

  @ObservationIgnored private let file: VocabularyFile
  @ObservationIgnored private let step: VocabularyStep
  @ObservationIgnored private var onDisk = Vocabulary()
  @ObservationIgnored private var needsApplying = false
  @ObservationIgnored private var applying: Task<Void, Never>?
  @ObservationIgnored private var opening: Task<Void, Never>?

  public convenience init(file: VocabularyFile) {
    self.init(file: file, step: VocabularyStep())
  }

  init(file: VocabularyFile, step: VocabularyStep) {
    self.file = file
    self.step = step
  }

  public nonisolated var processor: TextProcessor { step.processor }

  /// Launch, before the first dictation. Later calls read a file that could not be read again.
  public func load() async { await afterOpening { await $0.readFile() } }

  private func readFile() async {
    guard state != .ready else { return }
    do throws(VocabularyFile.ReadError) {
      onDisk = try await Self.read(file)
      words = onDisk.entries.map(Word.init)
      sort()
      state = .ready
      isSaved = true
    } catch {
      logger.error("Reading the vocabulary failed: \(String(describing: error), privacy: .public)")
      state = .unreadable(error)
    }
    await step.use(vocabulary)
  }

  /// One at a time, so that starting over never sets aside a file that `load` is reading.
  private func afterOpening(_ open: @escaping @MainActor (VocabularyStore) async -> Void) async {
    let previous = opening
    let task = Task {
      await previous?.value
      await open(self)
    }
    opening = task
    await task.value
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
    words[index].entry = words[index].entry.renamed(to: term)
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
    words[index].entry = words[index].entry.removing(where: { $0 == spelling })
    apply()
  }

  /// `form` is one of `ordinaryForms(of:)`.
  public func setAlways(_ always: Bool, _ form: String, for id: Word.ID) {
    guard let index = index(of: id), words[index].isAlways(form) != always else { return }
    words[index].entry = words[index].entry.changingAlways(form, to: always)
    apply()
  }

  /// What the user says for `word` that is also an ordinary word. A dictation keeps it unless it always
  /// changes.
  public func ordinaryForms(of word: Word) async -> [String] {
    await step.ordinaryForms(of: word.entry)
  }

  /// Returns the word, for `restore`.
  @discardableResult public func delete(_ id: Word.ID) -> Word? {
    guard let index = index(of: id) else { return nil }
    defer { apply() }
    return words.remove(at: index)
  }

  /// Brings a deleted word back. A word added since under the same term gets its spellings instead.
  public func restore(_ word: Word) {
    guard state == .ready else { return }
    guard let index = words.firstIndex(where: { $0.isNamed(word.term) }) else {
      insert(word)
      return
    }
    let entry = word.soundsLike.reduce(words[index].entry) { $0.adding($1) }
    words[index].entry = word.entry.always.reduce(entry) { $0.changingAlways($1) }
    apply()
  }

  /// Keeps the unreadable file under another name and starts an empty vocabulary.
  public func startOver() async { await afterOpening { await $0.setFileAside() } }

  private func setFileAside() async {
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

  /// Adds the word `right`, which may exist already, with `heard` as a wrong spelling. A `heard` that is
  /// nil or too short to have an effect adds the word alone. The form `always` replaces an ordinary word
  /// from now on. Nil when `right` has nothing to find a term by.
  @discardableResult func teach(_ heard: String?, as right: String, always: String? = nil) -> Word.ID? {
    guard let naming = add(right) else { return nil }
    let id =
      switch naming {
      case .done(let id), .taken(let id): id
      }
    if let heard { addSpelling(heard, to: id) }
    if let always { setAlways(true, always, for: id) }
    return id
  }

  /// Takes the wrong spelling `heard` from every word that has it, except the word `term`.
  func forget(_ heard: String, exceptIn term: String? = nil) {
    for index in words.indices where words[index].term != term {
      words[index].entry = words[index].entry.removing(heard)
    }
    apply()
  }

  /// What the words heard would do as a wrong spelling of `term`.
  struct Lesson {
    let term: String
    /// Another word that the words heard are themselves, so they can't be a wrong spelling.
    let owner: String?
    let effect: VocabularyStep.Effect
  }

  /// Judges the words at `range` where they stand in `transcript`. Changes nothing. Nil when `right` has
  /// nothing to find a term by.
  func lesson(_ range: Range<String.Index>, in transcript: String, as right: String) async -> Lesson? {
    guard let right = Self.term(right) else { return nil }
    let heard = String(transcript[range])
    // The latest correction wins, so `heard` leaves another word that has it.
    var entries = words.map { $0.isNamed(right) ? $0.entry : $0.entry.removing(heard) }
    let position = words.firstIndex { $0.isNamed(right) } ?? entries.endIndex
    if position == entries.endIndex { entries.append(Vocabulary.Entry(term: right)) }
    let owner = entries.indices.first {
      $0 != position && VocabularyIndex.isSame(entries[$0].term, as: heard)
    }
    let effect = await step.effect(
      of: range, in: transcript, on: Vocabulary(entries: entries), at: position)
    return Lesson(term: entries[position].term, owner: owner.map { entries[$0].term }, effect: effect)
  }

  func fixes() async -> [Word.ID: [String]] {
    let words = words
    let fixes = await step.fixes(of: Vocabulary(entries: words.map(\.entry)))
    return Dictionary(uniqueKeysWithValues: zip(words.map(\.id), fixes))
  }

  func word(named term: String) -> Word? {
    words.first { $0.isNamed(term) }
  }

  // MARK: Applying changes

  private func apply() {
    needsApplying = true
    guard applying == nil else { return }
    applying = Task {
      while needsApplying {
        needsApplying = false
        await step.use(vocabulary)
        await write()
      }
      applying = nil
    }
  }

  private var vocabulary: Vocabulary { Vocabulary(entries: words.map(\.entry)) }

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

  @concurrent private nonisolated static func read(
    _ file: VocabularyFile
  ) async throws(VocabularyFile.ReadError) -> Vocabulary {
    try file.load()
  }

  @concurrent private nonisolated static func write(_ vocabulary: Vocabulary, to file: VocabularyFile)
    async throws
  {
    // Damaged since the app read it, such as by an edit by hand.
    do { _ = try file.load() } catch { try file.setAside() }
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

  private static func term(_ text: String) -> String? {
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

extension Vocabulary.Entry {
  /// Adds a spelling that is neither the term nor known yet.
  func adding(_ spelling: String) -> Vocabulary.Entry {
    guard !isWritten(spelling) else { return self }
    var entry = self
    entry.soundsLike.append(spelling)
    return entry
  }

  func removing(_ spelling: String) -> Vocabulary.Entry {
    removing(where: { VocabularyIndex.isSame($0, as: spelling) })
  }

  /// A form that no spelling is left for does not always change any more.
  fileprivate func removing(where isRemoved: (String) -> Bool) -> Vocabulary.Entry {
    var entry = self
    entry.soundsLike.removeAll(where: isRemoved)
    let removed = soundsLike.filter(isRemoved)
    entry.always.removeAll { form in
      removed.contains { VocabularyIndex.isSame($0, as: form) }
        && !entry.soundsLike.contains { VocabularyIndex.isSame($0, as: form) }
    }
    return entry
  }

  /// The old term as a word is no form of the new one.
  fileprivate func renamed(to term: String) -> Vocabulary.Entry {
    var entry = self
    entry.term = term
    let forms = entry.forms
    entry.always.removeAll { form in !forms.contains { VocabularyIndex.isSame($0, as: form) } }
    return entry
  }

  /// What the user says for the term: the spellings and the term itself.
  var forms: [String] { soundsLike + [word] }

  /// The term as it is heard: without its capitals, and `.env` without its dot.
  var word: String { term.lowercased().trimmingCharacters(in: .alphanumerics.inverted) }

  func changingAlways(_ form: String, to always: Bool = true) -> Vocabulary.Entry {
    var entry = self
    entry.always.removeAll { VocabularyIndex.isSame($0, as: form) }
    if always { entry.always.append(forms.first { VocabularyIndex.isSame($0, as: form) } ?? form) }
    return entry
  }

  private func isWritten(_ spelling: String) -> Bool {
    ([term] + soundsLike).contains { $0.lowercased() == spelling.lowercased() }
  }
}
