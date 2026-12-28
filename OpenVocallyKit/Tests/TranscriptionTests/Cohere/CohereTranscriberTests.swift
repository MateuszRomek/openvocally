import Foundation
import ModelsTestSupport
import Testing

@testable import Models
@testable import Transcription

struct CohereTranscriberTests {
  static let vocabulary = "vocab.json"
  static let installedFiles = [
    "cohere_encoder_v3.mlmodelc", "cohere_cross_kv.mlmodelc",
    "cohere_decoder_cache_external_v5_int8.mlmodelc",
    vocabulary,
  ]

  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  var folder: URL { directory.appending(path: "q8") }

  func install(_ files: some Sequence<String>) throws {
    for file in files {
      let url = folder.appending(path: file)
      if file == Self.vocabulary {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: url)
      } else {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("junk".utf8).write(to: url.appending(path: "coremldata.bin"))
      }
    }
  }

  @Test func `the build names the pinned files`() {
    let build = CohereTranscriber.build(of: .nano)
    #expect(build.folder == "q8")
    #expect(build.files == Set(Self.installedFiles))
  }

  @Test(arguments: installedFiles)
  func `a missing file means not installed`(missing: String) async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    try install(Self.installedFiles.filter { $0 != missing })

    await #expect(throws: TranscriptionError.modelNotInstalled) {
      try await CohereTranscriber.load(.nano, modelDirectory: directory)
    }
  }

  @Test func `a missing folder means not installed`() async {
    await #expect(throws: TranscriptionError.modelNotInstalled) {
      try await CohereTranscriber.load(.nano, modelDirectory: directory)
    }
  }

  @Test func `a corrupt model fails without deleting it`() async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    try install(Self.installedFiles)

    await #expect(throws: TranscriptionError.engineFailed) {
      try await CohereTranscriber.load(.nano, modelDirectory: directory)
    }
    for file in Self.installedFiles {
      #expect(FileManager.default.fileExists(atPath: folder.appending(path: file).path))
    }
  }

  @Test(arguments: [0, 1, 1600, 15_999])
  func `a short recording is padded with silence to a second`(count: Int) {
    let samples = [Float](repeating: 0.5, count: count)
    let padded = CohereTranscriber.padded(samples)
    #expect(padded.count == 16_000)
    #expect(Array(padded.prefix(count)) == samples)
    #expect(padded.dropFirst(count).allSatisfy { $0 == 0 })
  }

  @Test(arguments: [16_000, 16_001, 600_000])
  func `a second or more is left alone`(count: Int) {
    let samples = [Float](repeating: 0.5, count: count)
    #expect(CohereTranscriber.padded(samples) == samples)
  }
}

struct CohereManifestTests {
  @Test func `Cohere installs every file FluidAudio loads`() {
    let build = CohereTranscriber.build(of: .nano)
    let manifest = HostedModel.cohereNano.pinned
    let paths = Set(manifest.files.map { manifest.localPath(for: $0) })
    for file in build.files {
      #expect(paths.contains { $0.hasPrefix("\(build.folder)/\(file)") }, "\(file)")
    }
  }
}
