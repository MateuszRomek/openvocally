import DictationCore
import VocabularyCore
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "vocabulary")

/// The text step that writes the user's terms their way. Runs off the main actor.
public actor VocabularyStep {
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
    let correction = index.correction(of: text)
    let ordinary = await dictionary.ordinaryWords(among: correction.questions, in: text)
    return correction.text(ordinary: ordinary)
  }

  public nonisolated var processor: TextProcessor {
    TextProcessor { transcript in Transcript(await self.corrected(transcript.text)) ?? transcript }
  }
}
