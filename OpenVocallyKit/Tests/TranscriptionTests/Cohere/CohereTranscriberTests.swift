import Foundation
import ModelsTestSupport
import Testing

@testable import Models
@testable import Transcription

struct CohereTranscriberTests {
  static let vocabulary = "vocab.json"

  static func installedFiles(of variant: CohereVariant) -> [String] {
    let decoder =
      switch variant {
      case .nano: "cohere_decoder_cache_external_v5_int8.mlmodelc"
      case .full: "cohere_decoder_cache_external_v5.mlmodelc"
      }
    return ["cohere_encoder_v3.mlmodelc", "cohere_cross_kv.mlmodelc", decoder, vocabulary]
  }

  static func folder(of variant: CohereVariant) -> String {
    switch variant {
    case .nano: "q8"
    case .full: "f16"
    }
  }

  static let variants: [CohereVariant] = [.nano, .full]

  let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  func install(_ files: some Sequence<String>, of variant: CohereVariant) throws {
    let folder = directory.appending(path: Self.folder(of: variant))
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

  @Test(arguments: variants)
  func `the build names the pinned files`(variant: CohereVariant) {
    let build = CohereTranscriber.build(of: variant)
    #expect(build.folder == Self.folder(of: variant))
    #expect(build.files == Set(Self.installedFiles(of: variant)))
  }

  @Test func `only Nano runs the whole model to stay warm`() {
    #expect(CohereTranscriber.build(of: .nano).ping == .silence)
    #expect(CohereTranscriber.build(of: .full).ping == .files)
  }

  @Test(arguments: variants, 0..<4)
  func `a missing file means not installed`(variant: CohereVariant, missing: Int) async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    var files = Self.installedFiles(of: variant)
    files.remove(at: missing)
    try install(files, of: variant)

    await #expect(throws: TranscriptionError.modelNotInstalled) {
      try await CohereTranscriber.load(variant, modelDirectory: directory)
    }
  }

  @Test func `a missing folder means not installed`() async {
    await #expect(throws: TranscriptionError.modelNotInstalled) {
      try await CohereTranscriber.load(.nano, modelDirectory: directory)
    }
  }

  @Test(arguments: variants)
  func `a corrupt model fails without deleting it`(variant: CohereVariant) async throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    let files = Self.installedFiles(of: variant)
    try install(files, of: variant)

    await #expect(throws: TranscriptionError.engineFailed) {
      try await CohereTranscriber.load(variant, modelDirectory: directory)
    }
    let folder = directory.appending(path: Self.folder(of: variant))
    for file in files {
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
  @Test(arguments: [(CohereVariant.nano, HostedModel.cohereNano), (.full, .cohereFull)])
  func `Cohere installs the files FluidAudio loads and no others`(
    variant: CohereVariant, model: HostedModel
  ) {
    #expect(model.engine == .cohere(variant))
    let build = CohereTranscriber.build(of: variant)
    let manifest = model.pinned
    let paths = Set(manifest.files.map { manifest.localPath(for: $0) })
    for file in build.files {
      #expect(paths.contains { $0.hasPrefix("\(build.folder)/\(file)") }, "\(file)")
    }
    let components = Set(paths.map { $0.split(separator: "/").prefix(2).joined(separator: "/") })
    #expect(components == Set(build.files.map { "\(build.folder)/\($0)" }))
  }
}
