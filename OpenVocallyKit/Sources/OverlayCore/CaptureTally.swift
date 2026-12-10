#if FEATURE_CAPTURE
  import Foundation

  /// What one dictation has captured so far, as the capture pill shows it. The screenshot and
  /// video work feeds it from the session; the pill only reads it.
  public struct CaptureTally: Sendable, Equatable {
    /// One saved capture, in pick order.
    public struct Item: Sendable, Equatable, Identifiable {
      /// The bare name inside the captures folder; the pill's trash removes the capture by it.
      public let fileName: String
      /// The file, for the thumbnail. nil without a captures folder.
      public let file: URL?
      /// Set for a video: its recorded length.
      public let video: Duration?
      public let source: String?

      public var id: String { fileName }

      public init(fileName: String, file: URL? = nil, video: Duration? = nil, source: String? = nil) {
        self.fileName = fileName
        self.file = file
        self.video = video
        self.source = source
      }
    }

    public var items: [Item]
    /// Set while a video records.
    var videoStartedAt: Date?

    public init(items: [Item] = [], videoStartedAt: Date? = nil) {
      self.items = items
      self.videoStartedAt = videoStartedAt
    }

    public static let empty = CaptureTally()

    public enum Shown: Sendable, Equatable {
      case captures([Item])
      case recording(since: Date)
    }

    /// A recording video outranks the saved captures; nil hides the pill.
    public var shown: Shown? {
      if let videoStartedAt { return .recording(since: videoStartedAt) }
      if !items.isEmpty { return .captures(items) }
      return nil
    }
  }
#endif
