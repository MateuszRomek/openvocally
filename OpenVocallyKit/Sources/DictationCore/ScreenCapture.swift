/// A screenshot or video taken during a dictation, complete on disk under its final name.
/// Only the capture store creates one, after the file is flushed and renamed into place, so
/// nothing can paste or save a half-written file.
public struct ScreenCapture: Sendable, Equatable {
  public enum Kind: Sendable, Equatable {
    case screenshot
    case video(duration: Duration)
  }

  /// The bare name inside the captures folder, never a path. Fixed when the file is written.
  public let fileName: String
  public let kind: Kind
  /// Unix time in milliseconds.
  public let createdAt: Int64

  package init(fileName: String, kind: Kind, createdAt: Int64) {
    self.fileName = fileName
    self.kind = kind
    self.createdAt = createdAt
  }
}

#if FEATURE_CAPTURE
  /// Where the pipeline sends captures whose dictation ended without a transcript.
  public struct ScreenCaptureSink: Sendable {
    public var discard: @Sendable ([ScreenCapture]) async -> Void

    public init(discard: @escaping @Sendable ([ScreenCapture]) async -> Void) {
      self.discard = discard
    }

    public static let none = ScreenCaptureSink(discard: { _ in })
  }
#endif
