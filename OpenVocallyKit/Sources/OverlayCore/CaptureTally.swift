#if FEATURE_CAPTURE
  import Foundation

  /// What one dictation has captured so far, as the capture pill shows it. The screenshot and
  /// video work feeds it from the session; the pill only reads it.
  public struct CaptureTally: Sendable, Equatable {
    public var screenshots: Int
    /// The newest screenshot's file, for the pill's thumbnail.
    public var lastScreenshot: URL?
    /// Set while a video records.
    public var videoStartedAt: Date?

    public init(screenshots: Int = 0, lastScreenshot: URL? = nil, videoStartedAt: Date? = nil) {
      self.screenshots = screenshots
      self.lastScreenshot = lastScreenshot
      self.videoStartedAt = videoStartedAt
    }

    public static let empty = CaptureTally()

    public enum Shown: Sendable, Equatable {
      case screenshots(count: Int, last: URL?)
      case recording(since: Date)
    }

    /// A recording video outranks the screenshots; nil hides the pill.
    public var shown: Shown? {
      if let videoStartedAt { return .recording(since: videoStartedAt) }
      if screenshots > 0 { return .screenshots(count: screenshots, last: lastScreenshot) }
      return nil
    }
  }
#endif
