#if FEATURE_CAPTURE
  import AVFoundation
  import CoreGraphics
  import DictationCore
  import Foundation
  import ScreenCaptureKit
  import Synchronization
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "capture")
  private let signposter = OSSignposter(subsystem: "com.openvocally.app", category: "latency")

  /// One video of a capture overlay pick, recorded with ScreenCaptureKit into an H.264 MP4 with
  /// no audio. Every window of this app is left out, the overlay and the pill included, also
  /// those that appear after the start; the cursor stays in, since a video often shows a flow.
  /// It records until `stop()` or `cap`, whichever comes first.
  final class VideoRecorder: NSObject, SCRecordingOutputDelegate, SCStreamDelegate, Sendable {
    static let cap: Duration = .seconds(5 * 60)
    /// H.264 encodes up to 4096 by 2304 pixels; a larger pick is scaled down to fit.
    private static let maxSize = CGSize(width: 4096, height: 2304)

    enum Failure: Error {
      case targetGone
      case stoppedBeforeFirstFrame
    }

    private enum Event {
      case started
      case finished
      case failed(any Error)
      case stop
    }

    private let selection: CaptureSelection
    private let cap: Duration
    private let onStart: @Sendable (Date) -> Void
    private let events: AsyncStream<Event>
    private let feed: AsyncStream<Event>.Continuation
    private let stopRequestedAt = Mutex<HostTime?>(nil)

    /// `onStart` gets the time of the first frame, for the pill's elapsed time.
    init(
      _ selection: CaptureSelection, cap: Duration = VideoRecorder.cap,
      onStart: @escaping @Sendable (Date) -> Void
    ) {
      self.selection = selection
      self.cap = cap
      self.onStart = onStart
      (events, feed) = AsyncStream.makeStream()
    }

    /// Ends the recording. Safe to call more than once and before the recording started.
    func stop() {
      stopRequestedAt.withLock { $0 = $0 ?? .now() }
      feed.yield(.stop)
    }

    /// When `stop()` was first called, for the CAP-04 mark.
    var stoppedAt: HostTime? { stopRequestedAt.withLock { $0 } }

    /// Writes the video to `url` and returns its length once the file is complete.
    /// `selectedAt` is the pick, the start of CAP-03.
    @concurrent func record(to url: URL, selectedAt: HostTime) async throws -> Duration {
      let (filter, configuration) = try await setUp()
      let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
      let recording = SCRecordingOutputConfiguration()
      recording.outputURL = url
      recording.videoCodecType = .h264
      recording.outputFileType = .mp4
      let output = SCRecordingOutput(configuration: recording, delegate: self)
      try stream.addRecordingOutput(output)
      try await stream.startCapture()

      var capTimer: Task<Void, Never>?
      defer { capTimer?.cancel() }
      var started = false
      waiting: for await event in events {
        switch event {
        case .started:
          started = true
          let ms = HostTime.now().milliseconds(since: selectedAt)
          signposter.emitEvent("CAP-03", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
          onStart(.now)
          capTimer = Task { [cap] in
            try? await Task.sleep(for: cap)
            guard !Task.isCancelled else { return }
            logger.notice("Video reached its cap")
            self.stop()
          }
        case .stop:
          break waiting
        case .failed(let error):
          try? await stream.stopCapture()
          throw error
        case .finished:
          break
        }
      }
      try await stream.stopCapture()
      for await event in events {
        switch event {
        case .finished:
          guard started else { throw Failure.stoppedBeforeFirstFrame }
          return .seconds(output.recordedDuration.seconds)
        case .failed(let error):
          throw error
        case .started, .stop:
          continue
        }
      }
      throw CancellationError()
    }

    private func setUp() async throws -> (SCContentFilter, SCStreamConfiguration) {
      let content = try await Screenshotter.content(for: selection.target, excluding: [])
      let pid = ProcessInfo.processInfo.processIdentifier
      let own = content.applications.filter { $0.processID == pid }
      let configuration = SCStreamConfiguration()
      configuration.showsCursor = true
      configuration.capturesAudio = false
      configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)

      let filter: SCContentFilter
      let frame: CGRect
      switch selection.target {
      case .window(let id):
        guard let window = content.windows.first(where: { $0.windowID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(desktopIndependentWindow: window)
        frame = window.frame
      case .display(let id):
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        frame = display.frame
      case .area(let rect, let id):
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        frame = rect.intersection(display.frame)
        configuration.sourceRect = frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
      }
      let size = Self.pixelSize(points: frame.size, scale: CGFloat(filter.pointPixelScale))
      configuration.width = size.width
      configuration.height = size.height
      return (filter, configuration)
    }

    /// CAP-04: the stop request to the video sealed under its final name.
    static func sealed(since stoppedAt: HostTime) {
      let ms = HostTime.now().milliseconds(since: stoppedAt)
      signposter.emitEvent("CAP-04", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
    }

    /// Native pixels, scaled down to what H.264 encodes, in even numbers as the encoder needs.
    static func pixelSize(points: CGSize, scale: CGFloat) -> (width: Int, height: Int) {
      let width = points.width * scale
      let height = points.height * scale
      let long = max(width, height)
      let short = min(width, height)
      let fit = min(1, maxSize.width / max(long, 1), maxSize.height / max(short, 1))
      func even(_ value: CGFloat) -> Int { max(2, Int((value * fit / 2).rounded(.down)) * 2) }
      return (even(width), even(height))
    }

    func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
      feed.yield(.started)
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
      feed.yield(.finished)
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
      feed.yield(.failed(error))
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
      feed.yield(.failed(error))
    }
  }
#endif
