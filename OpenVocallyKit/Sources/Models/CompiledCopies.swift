import Darwin
import Foundation
import Synchronization
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "models")

/// The copies Core ML compiles on a model's first load. It keeps them in the app's Caches folder
/// after the model's files are gone, 4.25 GB for Cohere Transcribe 2.0.
///
/// Core ML names a copy by a hash that doesn't identify the model. So a copy that appears while
/// only one model loads gets that model's id in an extended attribute. Any other copy stays
/// unmarked, and every delete removes it, since keeping one can waste gigabytes. That can cost
/// another model its copy: it keeps working, and its next load compiles again, once, in about
/// half a minute on an M1 Pro.
package final class CompiledCopies: Sendable {
  static let attribute = "com.openvocally.model"

  /// Holds one folder per macOS build, with one folder per copy in each.
  let root: URL
  private var deleteMarker: URL {
    root.deletingLastPathComponent().appending(path: "com.openvocally.interrupted-delete")
  }
  private let state = Mutex(State())

  private struct State {
    var loads = 0
    /// The only model that loaded since `loads` was last zero, or nil after a second one joined.
    var owner: HostedModel?
    /// The copies from before those loads.
    var earlier: Set<URL> = []
    /// Set by a delete during those loads, for when the last one ends.
    var kept: Set<String>?
  }

  package init(root: URL) { self.root = root }

  convenience init(bundleIdentifier: String) {
    self.init(
      root: URL.cachesDirectory
        .appending(path: bundleIdentifier, directoryHint: .isDirectory)
        .appending(path: "com.apple.e5rt.e5bundlecache", directoryHint: .isDirectory))
  }

  func loadBegan(_ model: HostedModel) {
    state.withLock { state in
      if state.loads == 0 {
        state.owner = model
        state.earlier = Set(copies())
      } else if state.owner != model {
        state.owner = nil
      }
      state.loads += 1
    }
  }

  func loadEnded() {
    state.withLock { state in
      state.loads -= 1
      guard state.loads == 0 else { return }
      if let owner = state.owner {
        for copy in Set(copies()).subtracting(state.earlier) { Self.mark(copy, as: owner) }
      }
      if let kept = state.kept { finishDelete(keeping: kept) }
      state.kept = nil
    }
  }

  var hasInterruptedDelete: Bool { FileManager.default.fileExists(atPath: deleteMarker.path) }

  /// Runs `removeFiles`, then removes the copies, also when it throws. A quit or a crash at any
  /// point leaves the marker for the next launch.
  func delete(
    keeping kept: () -> Set<String>, removingFiles removeFiles: () throws -> Void
  ) rethrows {
    do {
      try FileManager.default.createDirectory(
        at: deleteMarker.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data().write(to: deleteMarker, options: .atomic)
    } catch {
      logger.error("Couldn't mark a delete: \(error.localizedDescription, privacy: .private)")
    }
    defer { removeCopies(keeping: kept()) }
    try removeFiles()
  }

  /// Removes every copy not marked for a model in `kept`. A running load may still be writing an
  /// unmarked copy, so those wait until the last load ends.
  func removeCopies(keeping kept: Set<String>) {
    state.withLock { state in
      if state.loads > 0 {
        remove(keeping: kept, unmarked: false)
        state.kept = state.kept?.intersection(kept) ?? kept
      } else {
        finishDelete(keeping: kept)
      }
    }
  }

  /// Keeps the marker when a copy couldn't be removed, so the next launch tries again.
  private func finishDelete(keeping kept: Set<String>) {
    guard remove(keeping: kept, unmarked: true) else { return }
    try? FileManager.default.removeItem(at: deleteMarker)
  }

  /// False when a copy couldn't be removed.
  @discardableResult private func remove(keeping kept: Set<String>, unmarked: Bool) -> Bool {
    var removedAll = true
    for copy in copies() {
      guard Self.owner(of: copy).map({ !kept.contains($0) }) ?? unmarked else { continue }
      do { try FileManager.default.removeItem(at: copy) } catch {
        logger.error("Couldn't delete a compiled copy: \(error.localizedDescription, privacy: .private)")
        removedAll = false
      }
    }
    return removedAll
  }

  /// Only real folders two levels under `root`, so a symbolic link can't lead a delete outside.
  func copies() -> [URL] {
    Self.folders(in: root).flatMap(Self.folders(in:))
  }

  private static func folders(in folder: URL) -> [URL] {
    guard isFolder(folder) else { return [] }
    let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    return (entries ?? []).filter(isFolder)
  }

  private static func isFolder(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
  }

  static func owner(of copy: URL) -> String? {
    var value = [UInt8](repeating: 0, count: 256)
    let length = getxattr(copy.path, attribute, &value, value.count, 0, XATTR_NOFOLLOW)
    return length > 0 ? String(decoding: value.prefix(length), as: UTF8.self) : nil
  }

  /// A copy that can't be marked counts as unmarked, so a failure costs only a compile.
  private static func mark(_ copy: URL, as model: HostedModel) {
    let value = Array(model.rawValue.utf8)
    setxattr(copy.path, attribute, value, value.count, 0, XATTR_NOFOLLOW)
  }
}
