import CoreGraphics
import DictationCore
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
  static func untilFinished(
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

/// One recording between the app that ends it and the recorder that seals its file.
public final class CaptureVideoRun: Sendable {
  /// The user discarded it on the pill; the capture store deletes the file.
  struct Discarded: Error {}

  private let onEnd: @Sendable () -> Void
  private let events: AsyncStream<CaptureVideo.Event>
  private let feed: AsyncStream<CaptureVideo.Event>.Continuation
  private let stopRequestedAt = Mutex<HostTime?>(nil)
  private let discarded = Mutex(false)

  /// `onEnd` runs as soon as the recording is known to be over, before the file is sealed when the
  /// app ends it. It may run more than once.
  public init(onEnd: @escaping @Sendable () -> Void) {
    self.onEnd = onEnd
    (events, feed) = AsyncStream.makeStream()
  }

  /// When `stop()` was first called. Nil when macOS ended the recording.
  public var stoppedAt: HostTime? { stopRequestedAt.withLock { $0 } }

  /// Ends the recording. Safe to call more than once and before the recording started.
  public func stop() {
    stopRequestedAt.withLock { $0 = $0 ?? .now() }
    hear(.stop)
  }

  /// Ends the recording and makes `untilSealed` throw.
  public func discard() {
    discarded.withLock { $0 = true }
    stop()
  }

  /// What the recorder reports, on any thread.
  public func hear(_ event: CaptureVideo.Event) {
    feed.yield(event)
    switch event {
    case .stop, .finished, .failed: onEnd()
    case .started: break
    }
  }

  /// Returns once the file is complete. Throws as `CaptureVideo.untilFinished` does, and for a
  /// discarded recording.
  public func untilSealed(
    deadline: Duration, onStart: () -> Void, stopCapture: () async -> Void
  ) async throws {
    try await CaptureVideo.untilFinished(
      events, deadline: deadline, onStart: onStart, stopCapture: stopCapture)
    guard !discarded.withLock({ $0 }) else { throw Discarded() }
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
