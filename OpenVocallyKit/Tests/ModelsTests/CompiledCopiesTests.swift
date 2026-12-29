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

  @Test func `deleting a model deletes its compiled copies and keeps every other one`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try Fixture.install(.parakeetV3, in: folder)
    try compile("unknown")
    try await folder.compiling(.parakeetV3) { try compile("parakeet") }
    try await folder.compiling(.cohereFull) {
      try compile("encoder")
      try compile("decoder")
    }
    try await folder.compiling(.cohereFull) { try compile("encoder", build: "26C5") }

    try folder.delete(.cohereFull)

    #expect(copies == ["unknown", "parakeet"])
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

  @Test func `a copy made while another model loads is not given to that model`() async throws {
    defer { cleanUp() }
    try Fixture.install(.cohereFull, in: folder)
    try Fixture.install(.parakeetV3, in: folder)
    try await folder.compiling(.cohereFull) {
      try await folder.compiling(.parakeetV3) { try compile("encoder") }
    }
    try folder.delete(.parakeetV3)
    #expect(copies == ["encoder"])
    try folder.delete(.cohereFull)
    #expect(copies.isEmpty)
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

  @Test func `a missing cache doesn't fail a delete`() throws {
    defer { cleanUp() }
    try Fixture.install(.parakeetV3, in: folder)
    try folder.delete(.parakeetV3)
    #expect(!folder.isInstalled(.parakeetV3))
  }
}
