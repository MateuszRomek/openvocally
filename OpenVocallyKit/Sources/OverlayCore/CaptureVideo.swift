#if FEATURE_CAPTURE
  import CoreGraphics
  import Foundation

  /// The pure parts of a capture video: its encoded size and the bound on its finish.
  public enum CaptureVideo {
    /// 3840 by 2160 at 60 fps stays within H.264 Level 5.2 (2,073,600 macroblocks a second);
    /// 4096 by 2304 at 60 fps does not. A larger pick is scaled down to fit.
    static let maxSize = CGSize(width: 3840, height: 2160)

    /// Native pixels, scaled down to fit `maxSize` in either orientation, in even numbers as the
    /// encoder needs.
    public static func pixelSize(points: CGSize, scale: CGFloat) -> (width: Int, height: Int) {
      let width = points.width * scale
      let height = points.height * scale
      let long = max(width, height)
      let short = min(width, height)
      let fit = min(1, maxSize.width / max(long, 1), maxSize.height / max(short, 1))
      func even(_ value: CGFloat) -> Int { max(2, Int((value * fit / 2).rounded(.down)) * 2) }
      return (even(width), even(height))
    }

    struct DeadlinePassed: Error {}

    /// Runs `body` and throws `DeadlinePassed` if it has not returned within `deadline`. `body`
    /// is cancelled then, so it must end on cancellation, as an `AsyncStream` loop does.
    public static func within<T: Sendable>(
      _ deadline: Duration, _ body: @escaping @Sendable () async throws -> T
    ) async throws -> T {
      try await withThrowingTaskGroup(of: T?.self) { group in
        group.addTask { try await body() }
        group.addTask {
          try await Task.sleep(for: deadline)
          return nil
        }
        defer { group.cancelAll() }
        guard let first = try await group.next(), let value = first else { throw DeadlinePassed() }
        return value
      }
    }
  }

  /// What the capture pill shows of the saved captures and the video recording now, as the
  /// Capture key feeds it.
  /// A video counts only from its first frame to its end, so the pill stops counting at the cap
  /// or a failure even while the dictation goes on.
  public struct CapturePillState: Sendable, Equatable {
    private var saved = CaptureTally.empty
    private var videoStartedAt: Date?
    private var recording = false

    public init() {}

    public var tally: CaptureTally {
      var tally = saved
      tally.videoStartedAt = videoStartedAt
      return tally
    }

    /// The session's saved captures changed: a pick saved, a video sealed or a capture removed.
    public mutating func capturesChanged(_ tally: CaptureTally) { saved = tally }

    /// From the Video pick until the video ends: the Capture key stops it instead of opening the bar.
    public var isRecording: Bool { recording }

    public mutating func videoPicked() { recording = true }

    /// A start reported after the video ended is ignored.
    public mutating func videoStarted(at date: Date) {
      guard recording else { return }
      videoStartedAt = date
    }

    /// At the cap, a failure or the stop.
    public mutating func videoEnded() {
      recording = false
      videoStartedAt = nil
    }
  }
#endif
