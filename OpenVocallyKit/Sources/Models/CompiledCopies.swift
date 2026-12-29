import Darwin
import Foundation
import Synchronization
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "models")

/// The copies Core ML compiles on a model's first load. It keeps them in the app's Caches folder
/// after the model's files are gone, 4.25 GB for Cohere Transcribe 2.0.
///
/// Core ML names a copy by a hash and doesn't always write down the model it came from. So a copy
/// that appears while one model loads gets that model's id in an extended attribute, and a delete
/// removes the copies that carry the id. A copy without one stays.
package final class CompiledCopies: Sendable {
  static let attribute = "com.openvocally.model"

  /// Holds one folder per macOS build, with one folder per copy in each.
  let root: URL
  private let state = Mutex(State())

  private struct State {
    var loading: [HostedModel] = []
    /// The copies that were there before the loads running now, or already carry an id.
    var known: Set<URL> = []
  }

  package init(root: URL) {
    self.root = root
  }

  convenience init(bundleIdentifier: String) {
    self.init(
      root: URL.cachesDirectory
        .appending(path: bundleIdentifier, directoryHint: .isDirectory)
        .appending(path: "com.apple.e5rt.e5bundlecache", directoryHint: .isDirectory))
  }

  func loadBegan(_ model: HostedModel) {
    state.withLock { state in
      if state.loading.isEmpty { state.known = Set(copies()) } else { claim(&state) }
      state.loading.append(model)
    }
  }

  func loadEnded(_ model: HostedModel) {
    state.withLock { state in
      claim(&state)
      if let index = state.loading.firstIndex(of: model) { state.loading.remove(at: index) }
    }
  }

  /// Marks the copies that appeared since the last call. While two models load at once a new copy
  /// could be from either, so it waits until one of them is done.
  private func claim(_ state: inout State) {
    guard let model = state.loading.first, state.loading.allSatisfy({ $0 == model }) else { return }
    let new = Set(copies()).subtracting(state.known)
    for copy in new { Self.mark(copy, as: model) }
    state.known.formUnion(new)
  }

  func delete(of model: HostedModel) {
    var unknown = 0
    for copy in copies() {
      switch Self.owner(of: copy) {
      case model.rawValue:
        do {
          try FileManager.default.removeItem(at: copy)
        } catch {
          logger.error(
            "Couldn't delete a compiled copy of \(model.rawValue, privacy: .public): \(error.localizedDescription, privacy: .private)"
          )
        }
      case nil: unknown += 1
      default: break
      }
    }
    if unknown > 0 {
      logger.notice("Kept \(unknown, privacy: .public) compiled copies of an unknown model")
    }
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

  private static func mark(_ copy: URL, as model: HostedModel) {
    let value = Array(model.rawValue.utf8)
    if setxattr(copy.path, attribute, value, value.count, 0, XATTR_NOFOLLOW) != 0 {
      logger.error("Couldn't mark a compiled copy of \(model.rawValue, privacy: .public)")
    }
  }
}
