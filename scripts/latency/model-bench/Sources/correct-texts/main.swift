import Foundation
import Vocabulary
import VocabularyCore

let usage = """
  correct-texts --corpus <dir> --in <texts.jsonl> --out <corrected.jsonl> [--sounds-like <json>]
  correct-texts --corpus <dir> --write-vocabulary <dir> [--sounds-like <json>]

    Corrects texts with the app's own text step and a corpus's vocabulary, so that
    scripts/vocabulary/report.py --before can score it. Prints the time per text.

    --in, --out          JSONL with a text per line, as report.py reads it; every other field is kept
    --sounds-like        term to its wrong spellings (default: <corpus>/sounds-like.json when it exists)
    --write-vocabulary   writes the app's vocabulary.json into a data folder instead
  """

struct UsageError: Error {}

struct Options {
  var corpus: URL?
  var soundsLike: URL?
  var input: URL?
  var output: URL?
  var dataFolder: URL?

  init(_ arguments: [String]) throws {
    var arguments = arguments[...]
    while let flag = arguments.popFirst() {
      guard let value = arguments.popFirst() else { throw UsageError() }
      switch flag {
      case "--corpus": corpus = URL(filePath: value, directoryHint: .isDirectory)
      case "--sounds-like": soundsLike = URL(filePath: value)
      case "--in": input = URL(filePath: value)
      case "--out": output = URL(filePath: value)
      case "--write-vocabulary": dataFolder = URL(filePath: value, directoryHint: .isDirectory)
      default: throw UsageError()
      }
    }
  }
}

func vocabulary(of corpus: URL, soundsLike file: URL?) throws -> Vocabulary {
  struct Corpus: Decodable { let vocabulary: [String: String] }
  let terms = try JSONDecoder().decode(
    Corpus.self, from: Data(contentsOf: corpus.appending(path: "corpus.json"))
  ).vocabulary.keys.sorted()
  let own = corpus.appending(path: "sounds-like.json")
  let forms = file ?? (FileManager.default.fileExists(atPath: own.path) ? own : nil)
  let soundsLike = try forms.map {
    try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: $0))
  }
  return Vocabulary(entries: terms.map { .init(term: $0, wrongSpellings: soundsLike?[$0] ?? []) })
}

func correct(_ input: URL, into output: URL, with vocabulary: Vocabulary) async throws {
  let step = VocabularyStep()
  await step.use(vocabulary)
  var lines: [String] = []
  var times: [Duration] = []
  for line in try String(contentsOf: input, encoding: .utf8).split(separator: "\n") {
    guard var row = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
      let text = row["text"] as? String
    else { throw CocoaError(.fileReadCorruptFile) }
    var corrected = text
    times.append(await ContinuousClock().measure { corrected = await step.corrected(text) })
    row["text"] = corrected
    let data = try JSONSerialization.data(
      withJSONObject: row, options: [.sortedKeys, .withoutEscapingSlashes])
    lines.append(String(decoding: data, as: UTF8.self))
  }
  try (lines.joined(separator: "\n") + "\n").write(to: output, atomically: true, encoding: .utf8)
  times.sort()
  if let slowest = times.last {
    print("\(times.count) texts, median \(times[times.count / 2]), max \(slowest)")
  }
}

do {
  let options = try Options(Array(CommandLine.arguments.dropFirst()))
  guard let corpus = options.corpus else { throw UsageError() }
  let vocabulary = try vocabulary(of: corpus, soundsLike: options.soundsLike)
  if let folder = options.dataFolder {
    try VocabularyFile(folder: folder).save(vocabulary)
  } else if let input = options.input, let output = options.output {
    try await correct(input, into: output, with: vocabulary)
  } else {
    throw UsageError()
  }
} catch is UsageError {
  FileHandle.standardError.write(Data((usage + "\n").utf8))
  exit(2)
} catch {
  FileHandle.standardError.write(Data("error: \(error)\n".utf8))
  exit(1)
}
