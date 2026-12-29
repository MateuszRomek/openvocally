import Foundation
import ModelsTestSupport
import Testing

@testable import Models

struct CompiledCopiesTests {
  let base = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  let folder: ModelFolder

  init() {
    folder = ModelFolder(
      root: base.appending(path: "models"), compiled: CompiledCopies(root: base.appending(path: "cache"))
    ) { Fixture.manifest($0) }
  }

  func cleanUp() { try? FileManager.default.removeItem(at: base) }

  /// Writes a copy as Core ML does: a folder named by a hash, in a folder per macOS build.
  func compile(_ name: String, build: String = "26B131") throws {
    let bundle = base.appending(path: "cache/\(build)/\(name)/\(name).bundle")
    try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
    try Data("program".utf8).write(to: bundle.appending(path: "H13S.e5"))
  }

  var copies: Set<String> { Set(folder.compiled?.copies().map(\.lastPathComponent) ?? []) }

  @Test func `deleting a model keeps only the copies of the other installed models`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try Fixture.install(.parakeetV3, in: folder)
    try compile("from an older version")
    try await folder.compiling(.parakeetV3) { try compile("parakeet") }
    try await folder.compiling(.parakeetUltra) { try compile("not installed") }
    try await folder.compiling(.cohereFull) {
      try compile("encoder")
      try compile("decoder")
    }
    try await folder.compiling(.cohereFull) { try compile("encoder", build: "26C5") }

    try folder.delete(.cohereFull)

    #expect(copies == ["parakeet"])
    #expect(folder.isInstalled(.parakeetV3))
  }

  @Test func `a copy that lands after the delete is deleted when the load ends`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try Fixture.install(.parakeetV3, in: folder)
    await #expect(throws: CancellationError.self) {
      try await folder.compiling(.cohereFull) {
        try compile("encoder")
        try folder.delete(.cohereFull)
        try await folder.compiling(.parakeetV3) { try compile("decoder") }
        throw CancellationError()
      }
    }
    #expect(copies.isEmpty)
  }

  @Test func `a copy left by a load the app quit in goes with the model`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try compile("half written")
    try await folder.compiling(.cohereFull) { try compile("encoder") }

    try folder.delete(.cohereFull)

    #expect(copies.isEmpty)
  }

  @Test(arguments: [true, false])
  func `a copy made while two models load goes with either one`(cohereFirst: Bool) async throws {
    defer { cleanUp() }
    let (first, second) =
      cohereFirst ? (HostedModel.cohereFull, HostedModel.parakeetV3) : (.parakeetV3, .cohereFull)
    for deleted in [first, second] {
      try Fixture.install(.cohereFull, in: folder)
      try Fixture.install(.parakeetV3, in: folder)
      let (firstBegan, start) = AsyncStream<Void>.makeStream()
      let (secondBegan, began) = AsyncStream<Void>.makeStream()
      let (firstEnded, ended) = AsyncStream<Void>.makeStream()
      async let later: Void = {
        for await _ in firstBegan {}
        try await folder.compiling(second) {
          began.finish()
          for await _ in firstEnded {}
          try compile("after the first load")
        }
      }()
      try await folder.compiling(first) {
        try compile("before the second load")
        start.finish()
        for await _ in secondBegan {}
        try compile("during both")
      }
      ended.finish()
      try await later

      try folder.delete(deleted)
      #expect(copies.isEmpty)
    }
  }

  @Test func `a delete leaves the copy another model's load is writing`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try Fixture.install(.parakeetV3, in: folder)
    try compile("half written")
    try await folder.compiling(.cohereFull) { try compile("encoder") }
    try await folder.compiling(.parakeetV3) {
      try compile("parakeet")
      try folder.delete(.cohereFull)
      #expect(copies == ["half written", "parakeet"])
    }
    #expect(copies == ["parakeet"])
  }

  @Test func `a delete removes the copies of a model whose files are already gone`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try await folder.compiling(.cohereFull) { try compile("encoder") }
    try FileManager.default.removeItem(at: folder.location(of: .cohereFull))

    #expect(throws: CocoaError.self) { try folder.delete(.cohereFull) }

    #expect(copies.isEmpty)
  }

  @Test func `downloading a model again removes the copies of its old files`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try Fixture.install(.parakeetV3, in: folder)
    try await folder.compiling(.parakeetV3) { try compile("parakeet") }
    try await folder.compiling(.cohereFull) { try compile("encoder") }

    try await ModelDownloader(folder: folder, fetcher: FakeFetcher())
      .install(.cohereFull, replacing: true) { _ in }

    #expect(copies == ["parakeet"])
    #expect(folder.isInstalled(.cohereFull))
  }

  @Test func `a delete never follows a symbolic link out of the cache`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    let outside = base.appending(path: "outside/copy")
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    try await folder.compiling(.cohereFull) {
      try compile("encoder")
      try FileManager.default.createSymbolicLink(
        at: base.appending(path: "cache/linked-build"),
        withDestinationURL: outside.deletingLastPathComponent())
      try FileManager.default.createSymbolicLink(
        at: base.appending(path: "cache/26B131/linked-copy"), withDestinationURL: outside)
    }

    try folder.delete(.cohereFull)

    #expect(copies.isEmpty)
    #expect(FileManager.default.fileExists(atPath: outside.path))
    #expect(CompiledCopies.owner(of: outside) == nil)
  }

  func relaunchAfterQuit(loading model: HostedModel, _ work: () throws -> Void) throws -> ModelFolder {
    let compiled = try #require(folder.compiled)
    compiled.loadBegan(model)
    try work()
    return ModelFolder(root: folder.root, compiled: CompiledCopies(root: compiled.root)) {
      Fixture.manifest($0)
    }
  }

  @Test func `a launch finishes a delete that the app quit during the load of`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try Fixture.install(.parakeetV3, in: folder)
    try await folder.compiling(.parakeetV3) { try compile("parakeet") }
    let relaunched = try relaunchAfterQuit(loading: .cohereFull) {
      try compile("encoder")
      try folder.delete(.cohereFull)
      try compile("after the delete")
    }

    relaunched.finishInterruptedDelete()
    #expect(copies == ["parakeet"])

    try compile("from a later load the app quit in")
    relaunched.finishInterruptedDelete()
    #expect(copies == ["parakeet", "from a later load the app quit in"])
  }

  @Test func `a launch finishes a delete that stopped after the files were gone`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try await folder.compiling(.cohereFull) { try compile("encoder") }
    let compiled = try #require(folder.compiled)
    try compiled.delete(
      keeping: { [] },
      removingFiles: {
        try FileManager.default.removeItem(at: folder.location(of: .cohereFull))
        #expect(copies == ["encoder"])
        folder.finishInterruptedDelete()
        #expect(copies.isEmpty)
      })
  }

  @Test func `a copy that couldn't be deleted goes at a later launch`() throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try compile("encoder")
    let build = base.appending(path: "cache/26B131").path
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: build)
    try folder.delete(.cohereFull)
    #expect(copies == ["encoder"])

    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: build)
    folder.finishInterruptedDelete()

    #expect(copies.isEmpty)
  }

  @Test func `a launch keeps every copy when no delete was interrupted`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try Fixture.install(.parakeetV3, in: folder)
    try compile("from an older version")
    try await folder.compiling(.parakeetV3) {
      try compile("parakeet")
      try folder.delete(.cohereFull)
    }
    try compile("half written")

    folder.finishInterruptedDelete()

    #expect(copies == ["parakeet", "half written"])
  }

  @Test func `a missing cache doesn't fail a delete`() throws {
    defer { cleanUp() }
    try Fixture.install(.parakeetV3, in: folder)
    try folder.delete(.parakeetV3)
    #expect(!folder.isInstalled(.parakeetV3))
  }
}
