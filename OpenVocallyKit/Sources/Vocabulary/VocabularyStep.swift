import DictationCore
import VocabularyCore
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary")

/// The text step that writes the user's terms their way. Runs off the main actor.
public actor VocabularyStep {
  /// A text that takes longer is pasted as it was heard, so the vocabulary never holds up a paste.
  private let limit: Duration
  /// How long a dictation waits for the spelling dictionaries.
  private static let patience = Duration.milliseconds(60)
  /// How long the Vocabulary page waits for them. No paste depends on it.
  private static let pagePatience = Duration.seconds(2)

  private let dictionary: any WordDictionary
  private var index = VocabularyIndex(Vocabulary())
  /// Each dictation as it was corrected. Only the newest one waits to be read.
  nonisolated let dictations: AsyncStream<CorrectedText>
  private nonisolated let dictated: AsyncStream<CorrectedText>.Continuation

  public init() {
    self.init(dictionary: SystemDictionary())
  }

  init(dictionary: any WordDictionary, limit: Duration = .milliseconds(150)) {
    self.dictionary = dictionary
    self.limit = limit
    (dictations, dictated) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
  }

  /// The next text is corrected with `vocabulary`.
  public func use(_ vocabulary: Vocabulary) async {
    index = VocabularyIndex(vocabulary)
    // The first lookup starts macOS's spelling service and language guess, so it goes before a dictation.
    _ = await dictionary.ordinaryWords(
      among: ["start"], in: "Start before the first dictation", patience: Self.patience)
  }

  public func corrected(_ text: String) async -> CorrectedText {
    guard !index.isEmpty else { return CorrectedText(unchanged: text) }
    let corrected = await withDeadline(limit) { [index, dictionary] in
      await Self.correct(text, with: index, asking: dictionary, patience: Self.patience)
    }
    if let corrected { return corrected }
    logger.notice("The vocabulary took too long for a text of \(text.utf8.count) bytes")
    return CorrectedText(unchanged: text)
  }

  /// How a text that was heard before reads with the vocabulary now in use.
  func reading(of heard: String) async -> CorrectedText {
    await Self.correct(heard, with: index, asking: dictionary, patience: Self.pagePatience)
  }

  /// What `entry` alone does to the words at `place`, in UTF-16 offsets of `heard`.
  func effect(of entry: Vocabulary.Entry, at place: Range<Int>, in heard: String) async -> TeachingEffect {
    func replaces(_ entry: Vocabulary.Entry) async -> Bool {
      let index = VocabularyIndex(Vocabulary(entries: [entry]))
      return await Self.correct(heard, with: index, asking: dictionary, patience: Self.pagePatience)
        .hasChange(at: place)
    }
    if await replaces(entry) { return .replaces }
    var always = entry
    always.always = true
    return await replaces(always) ? .isOrdinary : .none
  }

  /// Off this actor, which must stay free to end the wait.
  @concurrent private static func correct(
    _ text: String, with index: VocabularyIndex, asking dictionary: any WordDictionary, patience: Duration
  ) async -> CorrectedText {
    let correction = index.correction(of: text)
    let ordinary = await dictionary.ordinaryWords(
      among: correction.questions, in: text, patience: patience)
    return correction.corrected(ordinary: ordinary)
  }

  public nonisolated var processor: TextProcessor {
    TextProcessor { [self] transcript in
      let corrected = await corrected(transcript.text)
      dictated.yield(corrected)
      return Transcript(corrected.text) ?? transcript
    }
  }
}

/// What a taught word does to the words it was taught from.
public enum TeachingEffect: Sendable, Equatable {
  case replaces
  /// They are ordinary words, so only a term that replaces always replaces them.
  case isOrdinary
  /// Nothing can replace them, such as five words or two letters.
  case none
}

extension CorrectedText {
  fileprivate func hasChange(at place: Range<Int>) -> Bool {
    var start = 0
    for part in parts {
      let end = start + part.heard.utf16.count
      if case .changed = part, place.overlaps(start..<end) { return true }
      start = end
    }
    return false
  }
}
