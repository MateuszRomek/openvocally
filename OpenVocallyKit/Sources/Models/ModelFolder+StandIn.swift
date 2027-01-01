#if DEBUG
  import Foundation

  extension ModelFolder {
    /// Puts empty files of the pinned sizes in place, which take no disk space, so a screen can show
    /// `model` as installed without its download. It can't load.
    public func writeStandIn(for model: HostedModel) throws {
      let location = location(of: model)
      let manifest = manifest(of: model)
      for file in manifest.files {
        let url = model.isSingleFile ? location : location.appending(path: manifest.localPath(for: file))
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(file.size))
        try handle.close()
      }
    }
  }
#endif
