#if FEATURE_CAPTURE
  import DictationCore
  import Foundation

  /// The captures still on disk, ready to paste before the text. A capture whose file is gone,
  /// such as one deleted with its transcript since, is left out and counted.
  public struct SavedAttachments: Sendable, Equatable {
    public let attachments: [PasteAttachment]
    public let missing: Int

    public init(
      _ captures: [ScreenCapture], in folder: URL,
      exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) {
      attachments = captures.compactMap { PasteAttachment($0, in: folder) }.filter { exists($0.file) }
      missing = captures.count - attachments.count
    }
  }
#endif
