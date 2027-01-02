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
    public var wrongSpellings: [String] { entry.wrongSpellings }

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

  /// Why a wrong spelling can't be used.
  public enum Refusal: Sendable, Equatable {
    case tooShort(String)
    case tooLong(String)
    case hasSymbols(String)
    /// It is this word of the list itself.
    case isWord(String)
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

  /// Adds the word `text`, which may exist already, with more wrong spellings. A spelling with no effect
  /// is left out. Nil when `text` has nothing to find a term by. A word that exists never starts to
  /// have `mayHaveEnding`, and loses it without `mayHaveEnding` here.
  @discardableResult public func add(
    _ text: String, wrongSpellings: [String] = [], mayHaveEnding: Bool = false
  ) -> Word.ID? {
    guard state == .ready, let term = Self.term(text) else { return nil }
    let id =
      word(named: term)?.id ?? insert(Word(Vocabulary.Entry(term: term, mayHaveEnding: mayHaveEnding)))
    if let index = index(of: id) {
      if !mayHaveEnding { words[index].entry.mayHaveEnding = false }
      if !wrongSpellings.isEmpty {
        setWrongSpellings(words[index].wrongSpellings + wrongSpellings, at: index)
      }
    }
    apply()
    return id
  }

  /// Gives the word another term. When another word has that term, in some case, it gets the spellings and
  /// this word goes. Returns the word that has the term now.
  @discardableResult func rename(_ id: Word.ID, to text: String) -> Word.ID? {
    guard let index = index(of: id), let term = Self.term(text) else { return nil }
    if let word = word(named: term), word.id != id {
      let spellings = words.remove(at: index).wrongSpellings
      setWrongSpellings(word.wrongSpellings + spellings, of: word.id)
      return word.id
    }
    guard words[index].term != term else { return id }
    words[index].entry.term = term
    words[index].entry.mayHaveEnding = false
    words[index].entry.wrongSpellings.removeAll { $0 == term }
    forget(term, exceptIn: term)
    sort()
    apply()
    return id
  }

  /// Gives the word these wrong spellings and no others. Each leaves another word that has it. One with no
  /// effect is left out.
  func setWrongSpellings(_ spellings: [String], of id: Word.ID) {
    guard let index = index(of: id) else { return }
    words[index].entry.mayHaveEnding = false
    setWrongSpellings(spellings, at: index)
    apply()
  }

  private func setWrongSpellings(_ spellings: [String], at index: Int) {
    let term = words[index].term
    var entry = words[index].entry
    entry.wrongSpellings = []
    for spelling in spellings.map(Self.oneLine) where refusal(of: spelling, for: term) == nil {
      entry = entry.adding(spelling)
      forget(spelling, exceptIn: term)
    }
    words[index].entry = entry
  }

  /// Nil when `spelling` can be a wrong spelling of `term`.
  func refusal(of spelling: String, for term: String) -> Refusal? {
    let spelling = Self.oneLine(spelling)
    return switch VocabularyIndex.problem(with: spelling) {
    case .tooShort: .tooShort(spelling)
    case .tooLong: .tooLong(spelling)
    case .hasSymbols: .hasSymbols(spelling)
    case nil: owner(of: spelling, exceptFor: term).map(Refusal.isWord)
    }
  }

  /// The word that `heard` is itself, other than `term`.
  private func owner(of heard: String, exceptFor term: String) -> String? {
    words.first { !$0.isNamed(term) && VocabularyIndex.isSame($0.term, as: heard) }?.term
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
    if !words.contains(where: { $0.isNamed(word.term) }) { insert(word) }
    add(word.term, wrongSpellings: word.wrongSpellings, mayHaveEnding: word.entry.mayHaveEnding)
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

  /// Takes the wrong spelling `heard` from every word that has it, except the word `term`. Part of another
  /// change, which applies both.
  private func forget(_ heard: String, exceptIn term: String) {
    for index in words.indices where !words[index].isNamed(term) {
      words[index].entry = words[index].entry.removing(heard)
    }
  }

  /// What the words heard would do as a wrong spelling of `term`.
  struct Outcome {
    let term: String
    /// Another word that the words heard are themselves, so they can't be a wrong spelling.
    let owner: String?
    let effect: VocabularyStep.Effect
  }

  /// Judges the words at `range` where they stand in `transcript`. Changes nothing. Nil when `right` has
  /// nothing to find a term by.
  func outcome(of range: Range<String.Index>, in transcript: String, as right: String) async -> Outcome? {
    let heard = String(transcript[range])
    guard let (vocabulary, position) = vocabulary(with: right, insteadOf: heard) else { return nil }
    let term = vocabulary.entries[position].term
    let owner = owner(of: heard, exceptFor: term)
    let effect = await step.effect(of: range, in: transcript, on: vocabulary, at: position)
    return Outcome(term: term, owner: owner, effect: effect)
  }

  /// The words with `right` among them, and its position. The latest correction wins, so `heard` leaves
  /// another word that has it.
  private func vocabulary(
    with right: String, insteadOf heard: String, isBaseCertain: Bool = true
  ) -> (Vocabulary, position: Int)? {
    guard let right = Self.term(right) else { return nil }
    var entries = words.map { $0.isNamed(right) ? $0.entry : $0.entry.removing(heard) }
    let position = words.firstIndex { $0.isNamed(right) } ?? entries.endIndex
    if position == entries.endIndex {
      entries.append(Vocabulary.Entry(term: right, mayHaveEnding: !isBaseCertain))
    } else if isBaseCertain {
      entries[position].mayHaveEnding = false
    }
    return (Vocabulary(entries: entries), position)
  }

  /// Saves a fix in a transcript: the words at `range` of `text` should be the word `right`. They become a
  /// wrong spelling unless the word alone already writes them. Returns the word. Nil when nothing was saved,
  /// because `right` is not usable or the words heard are another word.
  @discardableResult public func save(
    _ range: Range<String.Index>, in text: String, as right: String
  ) async -> String? {
    let heard = String(text[range])
    return await save(heard, as: right) { [step] vocabulary, position in
      let effect = await step.effect(of: range, in: text, on: vocabulary, at: position)
      return effect == .isWritten ? nil : heard
    }
  }

  /// As `save`, for what the person wrote in place of the words heard, with its ending. The word gets a wrong
  /// spelling only when it needs one, without the ending if that works. Without `isBaseCertain` a new word is
  /// marked with `mayHaveEnding`.
  @discardableResult public func learn(
    _ range: Range<String.Index>, in text: String, as right: String, written: String,
    isBaseCertain: Bool = true, by judge: VocabularyStep? = nil
  ) async -> String? {
    await save(String(text[range]), as: right, isBaseCertain: isBaseCertain) {
      [step = judge ?? step] vocabulary, position in
      await step.spelling(for: range, in: text, writtenAs: written, on: vocabulary, at: position)
    }
  }

  private func save(
    _ heard: String, as right: String, isBaseCertain: Bool = true,
    listing spelling: (_ vocabulary: Vocabulary, _ position: Int) async -> String?
  ) async -> String? {
    guard state == .ready,
      let (vocabulary, position) = vocabulary(with: right, insteadOf: heard, isBaseCertain: isBaseCertain)
    else { return nil }
    let term = vocabulary.entries[position].term
    guard owner(of: heard, exceptFor: term) == nil else { return nil }
    let spelling = await spelling(vocabulary, position)
    forget(heard, exceptIn: term)
    add(term, wrongSpellings: spelling.map { [$0] } ?? [], mayHaveEnding: !isBaseCertain)
    return term
  }

  #if FEATURE_LEARN_FROM_EDITS
    /// The words to offer after a person edited a paste, in field order. `paste` is where the pasted text
    /// stands in `field`, as the field was right after the paste.
    public func learnedWords(
      field: String, paste: Range<String.Index>, edited: String, by judge: VocabularyStep? = nil
    ) async -> [LearnedWord] {
      guard state == .ready else { return [] }
      return await (judge ?? step).learnedWords(
        field: field, paste: paste, edited: edited, knowing: vocabulary)
    }
  #endif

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
    forget(word.term, exceptIn: word.term)
    sort()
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

  private static func oneLine(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}

extension Vocabulary.Entry {
  /// Adds a spelling that is neither the term nor known yet. "cursor" for Cursor is one.
  fileprivate func adding(_ spelling: String) -> Vocabulary.Entry {
    guard spelling != term, !wrongSpellings.contains(where: { $0.lowercased() == spelling.lowercased() })
    else {
      return self
    }
    var entry = self
    entry.wrongSpellings.append(spelling)
    return entry
  }

  func removing(_ spelling: String) -> Vocabulary.Entry {
    var entry = self
    entry.wrongSpellings.removeAll { VocabularyIndex.isSame($0, as: spelling) }
    return entry
  }
}
