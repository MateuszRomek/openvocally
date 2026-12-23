import Foundation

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
  /// The app or display the capture shows, for its caption. Nil when no single app covers it
  /// or it was taken before sources were kept. Never a window title.
  public var source: String?

  package init(fileName: String, kind: Kind, createdAt: Int64, source: String? = nil) {
    self.fileName = fileName
    self.kind = kind
    self.createdAt = createdAt
    self.source = source
  }
}

/// Where the pipeline saves screenshots, and sends captures whose dictation ended without a
/// transcript.
public struct ScreenCaptureSink: Sendable {
  public enum Unavailable: Error { case noStore }
  /// Writes a video to the URL it gets and returns the recorded length.
  public typealias Recorder = @Sendable (URL) async throws -> Duration

  /// Writes PNG data under a new capture name and returns it once it is on disk.
  public var saveScreenshot: @Sendable (Data) async throws -> ScreenCapture
  /// Reserves a hidden file, lets the recorder write it and return the recorded length, then
  /// seals it as a video. A recorder that throws leaves no file behind.
  public var recordVideo: @Sendable (@escaping Recorder) async throws -> ScreenCapture
  public var discard: @Sendable ([ScreenCapture]) async -> Void

  public init(
    saveScreenshot: @escaping @Sendable (Data) async throws -> ScreenCapture,
    recordVideo: @escaping @Sendable (@escaping Recorder) async throws -> ScreenCapture = { _ in
      throw Unavailable.noStore
    },
    discard: @escaping @Sendable ([ScreenCapture]) async -> Void
  ) {
    self.saveScreenshot = saveScreenshot
    self.recordVideo = recordVideo
    self.discard = discard
  }

  public static let none = ScreenCaptureSink(
    saveScreenshot: { _ in throw Unavailable.noStore }, discard: { _ in })
}

#if DEBUG
  extension ScreenCapture {
    /// A capture no pick made, for harnesses that show synthetic ones.
    public static func synthetic(_ fileName: String, video: Duration?, source: String?) -> ScreenCapture {
      ScreenCapture(
        fileName: fileName, kind: video.map { .video(duration: $0) } ?? .screenshot, createdAt: 0,
        source: source)
    }
  }
#endif
