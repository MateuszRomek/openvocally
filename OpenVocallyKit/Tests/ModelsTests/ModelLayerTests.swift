import Foundation
import ModelsTestSupport
import Synchronization
import Testing

@testable import Models

struct ModelCatalogTests {
  @Test(arguments: ModelID.hosted)
  func `every pinned file has a size and a SHA-256`(model: HostedModel) {
    let manifest = model.pinned
    #expect(!manifest.files.isEmpty)
    #expect(manifest.revision.count == 40)
    for file in manifest.files {
      #expect(file.size > 0)
      #expect(file.sha256.count == 64)
    }
  }

  @Test func `files download from the pinned revision`() {
    let manifest = HostedModel.whisperTurbo.pinned
    #expect(
      manifest.remoteURL(for: manifest.files[0]).absoluteString
        == "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin"
    )
  }

  @Test func `only models macOS installs have nothing to download`() {
    #expect(
      ModelID.hosted.map(\.id) == [.parakeetV3, .parakeetUltra, .whisperTurbo, .cohereNano, .cohereFull])
  }

  @Test(arguments: ModelID.allCases)
  func `every model round-trips through its provider`(model: ModelID) {
    switch model.provider {
    case .hosted(let hosted): #expect(hosted.id == model)
    case .system(let system): #expect(system.id == model)
    }
  }

  @Test func `model IDs keep their stored raw values`() {
    #expect(
      ModelID.allCases.map(\.rawValue) == [
        "parakeet-tdt-0.6b-v3-coreml", "parakeet-ultra-coreml", "large-v3-turbo",
        "cohere-transcribe-2.0-nano-coreml", "cohere-transcribe-2.0-coreml", "apple-dictation-transcriber",
        "apple-speech-transcriber",
      ])
  }

  @Test func `models install under the bundle ID local-models folder`() {
    let folder = ModelFolder.default(bundleIdentifier: "com.openvocally.app.debug")
    #expect(
      folder.location(of: .parakeetV3).path(percentEncoded: false).hasSuffix(
        "Application Support/com.openvocally.app.debug/local-models/parakeet/parakeet-tdt-0.6b-v3-coreml/"))
    #expect(
      folder.location(of: .whisperTurbo).path().hasSuffix("local-models/whisper/ggml-large-v3-turbo.bin")
    )
    #expect(
      folder.location(of: .cohereNano).path().hasSuffix(
        "local-models/cohere/cohere-transcribe-2.0-nano-coreml/"))
  }

  @Test func `every hosted model has a speed and system models have none`() {
    #expect(
      ModelID.allCases.map(\.speed) == [.instant, .instant, .fast, .fast, .slow, nil, nil])
    #expect([ModelSpeed.instant, .fast, .slow].map(\.name) == ["Instant", "Fast", "Slow"])
  }

  @Test func `a Core ML model needs room for its compiled copy`() {
    let folder = ModelFolder(root: FileManager.default.temporaryDirectory)
    for model in [HostedModel.parakeetV3, .parakeetUltra, .cohereNano, .cohereFull] {
      #expect(folder.requiredSpace(for: model) == 2 * model.pinned.totalBytes)
    }
    #expect(folder.requiredSpace(for: .whisperTurbo) == HostedModel.whisperTurbo.pinned.totalBytes)
  }
}

struct ModelFolderTests {
  let folder = Fixture.folder()

  @Test func `a model is installed only when every file has its pinned size`() throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    #expect(!folder.isInstalled(.parakeetV3))
    try Fixture.install(.parakeetV3, in: folder)
    try Fixture.install(.whisperTurbo, in: folder)
    #expect(folder.isInstalled(.parakeetV3))
    #expect(folder.isInstalled(.whisperTurbo))
    #expect(!folder.isInstalled(.parakeetUltra))

    try Data("alph".utf8).write(to: folder.location(of: .parakeetV3).appending(path: "folder/a.bin"))
    #expect(!folder.isInstalled(.parakeetV3))
    try FileManager.default.removeItem(at: folder.location(of: .whisperTurbo))
    #expect(!folder.isInstalled(.whisperTurbo))
  }

  @Test func `the sweep removes downloads an hour old and keeps newer ones`() throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    let now = Date(timeIntervalSince1970: 1_000_000)
    let old = folder.stagingFolder(for: .parakeetV3, at: now.addingTimeInterval(-3600))
    let fresh = folder.stagingFolder(for: .whisperTurbo, at: now.addingTimeInterval(-60))
    for (url, age) in [(old, 3600.0), (fresh, 3599.0)] {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
      try FileManager.default.setAttributes(
        [.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: url.path)
    }
    try Fixture.install(.parakeetV3, in: folder)

    folder.sweepStaleDownloads(now: now)

    #expect(!FileManager.default.fileExists(atPath: old.path))
    #expect(FileManager.default.fileExists(atPath: fresh.path))
    #expect(folder.isInstalled(.parakeetV3))
  }
}

struct ModelDownloaderTests {
  let folder = Fixture.folder()

  func stagingEntries() -> [String] {
    Engine.allCases.flatMap { engine in
      let url = folder.root.appending(path: engine.rawValue)
      return ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter {
        $0.hasSuffix(".download")
      }
    }
  }

  @Test(arguments: [HostedModel.parakeetV3, .parakeetUltra, .whisperTurbo, .cohereNano, .cohereFull])
  func `a verified download is installed and the staging folder is gone`(model: HostedModel)
    async throws
  {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    let reports = Reports()
    try await ModelDownloader(folder: folder, fetcher: FakeFetcher()).install(model) { reports.append($0) }

    #expect(folder.isInstalled(model))
    #expect(stagingEntries().isEmpty)
    let total = Fixture.manifest(model).totalBytes
    #expect(reports.all.first == .downloading(received: 0, total: total))
    #expect(reports.all.contains(.downloading(received: total, total: total)))
    #expect(reports.all.last == .verifying)
  }

  @Test func `a file with the wrong bytes fails verification and installs nothing`() async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    let fetcher = FakeFetcher(overrides: ["folder/b.json": Data("{\"b\":2}".utf8)])

    await #expect(throws: DownloadError.corrupted) {
      try await ModelDownloader(folder: folder, fetcher: fetcher).install(.parakeetV3) { _ in }
    }
    #expect(!FileManager.default.fileExists(atPath: folder.location(of: .parakeetV3).path))
    #expect(stagingEntries().isEmpty)
  }

  @Test func `a network failure leaves no partial model`() async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    await #expect(throws: DownloadError.offline) {
      try await ModelDownloader(folder: folder, fetcher: FakeFetcher(failure: DownloadError.offline)).install(
        .parakeetV3
      ) { _ in }
    }
    #expect(!folder.isInstalled(.parakeetV3))
    #expect(stagingEntries().isEmpty)
  }

  static let requiredSpace: [(HostedModel, Int64)] = [
    (.parakeetV3, 2 * Fixture.manifest(.parakeetV3).totalBytes),
    (.whisperTurbo, Fixture.manifest(.whisperTurbo).totalBytes),
    (.cohereFull, 2 * Fixture.manifest(.cohereFull).totalBytes),
  ]

  @Test(arguments: requiredSpace)
  func `a model that does not fit downloads nothing`(model: HostedModel, required: Int64) async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    let fetcher = FakeFetcher()
    await #expect(throws: DownloadError.diskFull(requiredSpace: required)) {
      try await ModelDownloader(folder: folder, fetcher: fetcher, freeSpace: { _ in required - 1 })
        .install(model) { _ in }
    }
    #expect(fetcher.fetched.isEmpty)
    #expect(stagingEntries().isEmpty)

    try await ModelDownloader(folder: folder, fetcher: fetcher, freeSpace: { _ in required })
      .install(model) { _ in }
    #expect(folder.isInstalled(model))
  }

  @Test(arguments: requiredSpace, [CocoaError(.fileWriteOutOfSpace) as any Error, POSIXError(.ENOSPC)])
  func `a disk that fills up during the download reports the space the model needs`(
    model: (HostedModel, Int64), failure: any Error
  ) async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    await #expect(throws: DownloadError.diskFull(requiredSpace: model.1)) {
      try await ModelDownloader(folder: folder, fetcher: FakeFetcher(failure: failure)).install(model.0) {
        _ in
      }
    }
    #expect(!folder.isInstalled(model.0))
    #expect(stagingEntries().isEmpty)
  }

  @Test func `any other write error is a file system error`() async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    let fetcher = FakeFetcher(failure: CocoaError(.fileWriteNoPermission))
    await #expect(throws: DownloadError.fileSystem) {
      try await ModelDownloader(folder: folder, fetcher: fetcher).install(.parakeetV3) { _ in }
    }
  }

  @Test func `a volume that does not report its free space still downloads`() async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    try await ModelDownloader(folder: folder, fetcher: FakeFetcher(), freeSpace: { _ in nil })
      .install(.whisperTurbo) { _ in }
    #expect(folder.isInstalled(.whisperTurbo))
  }

  @Test func `the free space of a real folder is known`() throws {
    let free = try #require(ModelDownloader.freeSpace(at: FileManager.default.temporaryDirectory))
    #expect(free > 0)
  }

  @Test func `only one model downloads at a time`() async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    let fetcher = FakeFetcher(waits: true)
    let downloader = ModelDownloader(folder: folder, fetcher: fetcher)
    let first = Task { try await downloader.install(.parakeetV3) { _ in } }
    while fetcher.fetched.isEmpty { await Task.yield() }

    await #expect(throws: DownloadError.busy) { try await downloader.install(.whisperTurbo) { _ in } }
    fetcher.release()
    try await first.value
    #expect(folder.isInstalled(.parakeetV3))
    #expect(!folder.isInstalled(.whisperTurbo))
  }

  @Test func `cancelling stops the download and removes what it fetched`() async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    let fetcher = FakeFetcher(waits: true)
    let downloader = ModelDownloader(folder: folder, fetcher: fetcher)
    let task = Task { try await downloader.install(.parakeetV3) { _ in } }
    while fetcher.fetched.isEmpty { await Task.yield() }

    task.cancel()
    fetcher.release()
    await #expect(throws: DownloadError.cancelled) { try await task.value }
    #expect(fetcher.fetched == ["folder/a.bin"])
    #expect(!FileManager.default.fileExists(atPath: folder.location(of: .parakeetV3).path))
    #expect(stagingEntries().isEmpty)
  }

  @Test func `replacing keeps the old files until the new ones pass verification`() async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    try Fixture.install(.parakeetV3, in: folder)
    let broken = FakeFetcher(overrides: ["folder/a.bin": Data("alphX".utf8)])
    await #expect(throws: DownloadError.corrupted) {
      try await ModelDownloader(folder: folder, fetcher: broken).install(.parakeetV3, replacing: true) { _ in
      }
    }
    #expect(folder.isInstalled(.parakeetV3))

    let fetcher = FakeFetcher()
    try await ModelDownloader(folder: folder, fetcher: fetcher).install(.parakeetV3, replacing: true) { _ in }
    #expect(fetcher.fetched.sorted() == ["folder/a.bin", "folder/b.json"])
    #expect(folder.isInstalled(.parakeetV3))
  }

  @Test func `an installed model downloads nothing`() async throws {
    defer { try? FileManager.default.removeItem(at: folder.root) }
    try Fixture.install(.whisperTurbo, in: folder)
    let fetcher = FakeFetcher()
    try await ModelDownloader(folder: folder, fetcher: fetcher).install(.whisperTurbo) { _ in }
    #expect(fetcher.fetched.isEmpty)
  }
}

final class Reports: Sendable {
  private let state = Mutex<[DownloadProgress]>([])
  var all: [DownloadProgress] { state.withLock { $0 } }
  func append(_ progress: DownloadProgress) { state.withLock { $0.append(progress) } }
}
