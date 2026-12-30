import DictationCore
import VocabularyCore
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary")

/// The text step that writes the user's terms their way. Runs off the main actor.
public actor VocabularyStep {
  /// A text that takes longer is pasted as it was heard, so the vocabulary never holds up a paste.
  private static let limit = Duration.milliseconds(150)

  private let dictionary: any WordDictionary
  private var index = VocabularyIndex(Vocabulary())

  public init() {
    self.init(dictionary: SystemDictionary())
  }

  init(dictionary: any WordDictionary) {
    self.dictionary = dictionary
  }

  /// Uses the vocabulary in `file` from now on. A file that cannot be read leaves the current one.
  public func load(_ file: VocabularyFile) async {
    do {
      await use(try file.load())
    } catch {
      logger.error("Reading the vocabulary failed: \(String(describing: error), privacy: .private)")
    }
  }

  public func use(_ vocabulary: Vocabulary) async {
    index = VocabularyIndex(vocabulary)
    // The first lookup starts macOS's spelling service and language guess, so it goes before a dictation.
    _ = await dictionary.ordinaryWords(among: ["start"], in: "Start before the first dictation")
  }

  public func corrected(_ text: String) async -> String {
    guard !index.isEmpty else { return text }
    let corrected = await withDeadline(Self.limit) { [index, dictionary] in
      await Self.correct(text, with: index, asking: dictionary)
    }
    if let corrected { return corrected }
    logger.notice("The vocabulary took too long for a text of \(text.utf8.count) bytes")
    return text
  }

  /// Off this actor, which must stay free to end the wait.
  @concurrent private static func correct(
    _ text: String, with index: VocabularyIndex, asking dictionary: any WordDictionary
  ) async -> String {
    let correction = index.correction(of: text)
    let ordinary = await dictionary.ordinaryWords(among: correction.questions, in: text)
    return correction.text(ordinary: ordinary)
  }

  public nonisolated var processor: TextProcessor {
    TextProcessor { transcript in Transcript(await self.corrected(transcript.text)) ?? transcript }
  }
}
