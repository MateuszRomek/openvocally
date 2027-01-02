#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Foundation
  import Vocabulary
  import VocabularyCore

  let usage = """
    score-edits --ordinary <sentences.txt> <examples.jsonl>...

      Scores the words that the app would offer after an edit, and dictates each sentence again after
      the offers were saved. Fails when a line that must stay silent gets an offer.

      --ordinary   sentences, one per line, that must not change with every saved word in one vocabulary
    """

  struct Example: Decodable {
    struct Offer: Decodable {
      let heard: String
      let term: String
    }
    struct Entry: Decodable {
      let term: String
      let wrongSpellings: [String]
    }
    let id, before, pasted, after, edited: String
    let vocabulary: [Entry]
    let offers: [Offer]

    var field: String { before + pasted + after }
    var paste: Range<String.Index> {
      let start = field.index(field.startIndex, offsetBy: before.count)
      return start..<field.index(start, offsetBy: pasted.count)
    }
  }

  @MainActor func makeStore(_ entries: [Example.Entry] = []) async -> VocabularyStore {
    let store = VocabularyStore(file: VocabularyFile(folder: folder.appending(path: UUID().uuidString)))
    await store.load()
    for entry in entries { store.add(entry.term, wrongSpellings: entry.wrongSpellings) }
    await store.finish()
    return store
  }

  @MainActor func dictate(_ text: String, with store: VocabularyStore) async -> String {
    guard let transcript = Transcript(text) else { return text }
    // The first answer can come too late for a dictation, and then the lookup is ready.
    _ = await store.processor.process(transcript)
    return await store.processor.process(transcript).text
  }

  /// Without an English `'s`, which a correction keeps.
  func words(of label: String) -> String {
    VocabularyIndex.wrongSpelling(in: label, touching: label.startIndex..<label.endIndex)
      .map { String(label[$0]) } ?? label
  }

  func list(_ title: String, _ items: [String]) {
    print("\(title): \(items.count)")
    for item in items { print("  \(item)") }
  }

  /// Scores one file and returns the number of offers on lines that must stay silent.
  @MainActor func score(_ file: String, savingInto everything: VocabularyStore) async throws -> Int {
    let examples = try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n")
      .map { try JSONDecoder().decode(Example.self, from: Data($0.utf8)) }
    var unwanted: [String] = []
    var right: [String] = []
    var asWritten: [String] = []
    var wrong: [String] = []
    var missed: [String] = []
    var replays = 0
    var failedReplays: [String] = []
    for example in examples {
      let store = await makeStore(example.vocabulary)
      let field = example.field
      let offers = await store.learnedWords(field: field, paste: example.paste, edited: example.edited)
      var expected = example.offers
      for offer in offers {
        let line = "\(example.id) \(field[offer.range]) -> \(offer.term)"
        guard !example.offers.isEmpty else {
          unwanted.append(line)
          continue
        }
        guard let index = expected.firstIndex(where: { words(of: $0.heard) == field[offer.range] }) else {
          wrong.append(line)
          continue
        }
        let label = expected.remove(at: index)
        if offer.term == label.term {
          right.append(offer.isBaseCertain ? line : line + ", marked")
        } else if offer.term == offer.written {
          asWritten.append("\(line), base \(label.term)\(offer.isBaseCertain ? ", UNMARKED" : "")")
        } else {
          wrong.append("\(line), base \(label.term)")
        }
      }
      missed += expected.map { "\(example.id) \($0.heard) -> \($0.term)" }

      guard !offers.isEmpty else { continue }
      var wanted = field
      for offer in offers.reversed() { wanted.replaceSubrange(offer.range, with: offer.written) }
      for offer in offers {
        await store.learn(
          offer.range, in: field, as: offer.term, written: offer.written, isBaseCertain: offer.isBaseCertain)
        await everything.learn(
          offer.range, in: field, as: offer.term, written: offer.written, isBaseCertain: offer.isBaseCertain)
      }
      await store.finish()
      replays += 1
      let result = await dictate(field, with: store)
      if result != wanted {
        let entries = store.words.map { "\($0.term) \($0.wrongSpellings)" }.joined(separator: ", ")
        failedReplays.append("\(example.id) \(result) [\(entries)]")
      }
    }
    print("\n\(file): \(examples.count) lines, \(examples.count { $0.offers.isEmpty }) must stay silent")
    list("Offers on silent lines", unwanted)
    list("Right base form", right)
    list("Offered as written", asWritten)
    list("Wrong", wrong)
    list("Missed", missed)
    list("Dictated again and not as the person wrote it, of \(replays)", failedReplays)
    return unwanted.count
  }

  /// One fix in the middle of a long paste.
  @MainActor func printTime(of sentences: [String]) async {
    let words = sentences.joined(separator: " ").split(separator: " ")
    let text = (0..<2_000).map { words[$0 % words.count] }
    let field = (text[..<1_000] + ["wersela"] + text[1_000...]).joined(separator: " ")
    let edited = (text[..<1_000] + ["Vercela"] + text[1_000...]).joined(separator: " ")
    let store = await makeStore()
    var times: [Duration] = []
    for _ in 0..<10 {
      times.append(
        await ContinuousClock().measure {
          _ = await store.learnedWords(field: field, paste: field.startIndex..<field.endIndex, edited: edited)
        })
    }
    print("Time on 2,000 words: first \(times[0]), median \(times.sorted()[5]), max \(times.max() ?? .zero)")
  }

  let arguments = CommandLine.arguments.dropFirst()
  guard arguments.count > 2, arguments.first == "--ordinary" else {
    FileHandle.standardError.write(Data((usage + "\n").utf8))
    exit(2)
  }
  let folder = FileManager.default.temporaryDirectory.appending(path: "score-edits-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: folder) }
  let sentences = try String(contentsOfFile: arguments[arguments.startIndex + 1], encoding: .utf8)
    .split(separator: "\n").map(String.init)
  let everything = await makeStore()
  var unwanted = 0
  for file in arguments.dropFirst(2) { unwanted += try await score(file, savingInto: everything) }
  await everything.finish()
  var changed: [String] = []
  for sentence in sentences {
    let result = await dictate(sentence, with: everything)
    if result != sentence { changed.append(result) }
  }
  print("\nEvery saved word in one vocabulary: \(everything.words.count) words")
  list("Ordinary sentences changed, of \(sentences.count)", changed)
  await printTime(of: sentences)
  if unwanted > 0 { exit(1) }
#else
  import Foundation

  FileHandle.standardError.write(Data("score-edits: build with -Xswiftc -DFEATURE_LEARN_FROM_EDITS\n".utf8))
  exit(2)
#endif
