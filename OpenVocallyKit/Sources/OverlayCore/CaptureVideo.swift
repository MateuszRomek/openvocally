import CoreGraphics
import Foundation
import Synchronization

/// The pure parts of a capture video: its encoded size, its end and the bound on its finish.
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

  /// What happens to a recording, from ScreenCaptureKit and from the app.
  public enum Event: Sendable {
    case started
    /// The file is complete.
    case finished
    case failed(any Error)
    /// The recording should end; its file is not complete yet.
    case stop
  }

  /// Returns once the recording's file is complete. Throws if the recording fails, ends before
  /// its first frame or does not finish within `deadline` of its stop.
  public static func untilFinished(
    _ events: AsyncStream<Event>, deadline: Duration, onStart: () -> Void,
    stopCapture: () async -> Void
  ) async throws {
    var started = false
    waiting: for await event in events {
      switch event {
      case .started:
        started = true
        onStart()
      case .stop:
        break waiting
      case .failed(let error):
        await stopCapture()
        throw error
      case .finished:
        // The Stop in the macOS menu bar only finishes the file: the stream runs on, and
        // stopping it reports no second finish.
        await stopCapture()
        guard started else { throw StoppedBeforeFirstFrame() }
        return
      }
    }
    await stopCapture()
    try await within(deadline) {
      for await event in events {
        switch event {
        case .finished: return
        case .failed(let error): throw error
        case .started, .stop: continue
        }
      }
      throw CancellationError()
    }
    guard started else { throw StoppedBeforeFirstFrame() }
  }

  struct StoppedBeforeFirstFrame: Error {}

  struct DeadlinePassed: Error {}

  /// Runs `body` and throws `DeadlinePassed` if it has not returned within `deadline`. `body`
  /// is cancelled then, so it must end on cancellation, as an `AsyncStream` loop does.
  static func within<T: Sendable>(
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

/// A video's end, run at most once. The recorder reports its own end, but a video that fails
/// before it records reports none, so the video's save task ends it too.
public final class CaptureVideoEnd: Sendable {
  private let ended = Mutex(false)
  private let action: @Sendable () -> Void

  public init(_ action: @escaping @Sendable () -> Void) {
    self.action = action
  }

  public func callAsFunction() {
    let first = ended.withLock { ended in
      defer { ended = true }
      return !ended
    }
    if first { action() }
  }

  /// The video's save task finished; a failed one ends the video if nothing else did.
  public func saveFinished(saved: Bool) {
    if !saved { self() }
  }
}
