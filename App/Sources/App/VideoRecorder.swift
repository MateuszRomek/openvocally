import AVFoundation
import CoreGraphics
import DictationCore
import Foundation
import Overlay
import OverlayCore
import ScreenCaptureKit
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "capture")
private let signposter = OSSignposter(subsystem: "com.openvocally.app", category: "latency")

/// One video of a capture overlay pick, recorded with ScreenCaptureKit into an H.264 MP4 with
/// no audio. Every window of this app is left out, the overlay and the pill included, also
/// those that appear after the start; the cursor stays in, since a video often shows a flow.
/// It records until `stop()`, `cap` or the Stop in the macOS menu bar, whichever comes first.
final class VideoRecorder: NSObject, CaptureRecording, SCRecordingOutputDelegate, SCStreamDelegate, Sendable {
  static let cap: Duration = .seconds(5 * 60)
  /// How long ScreenCaptureKit gets to report the file finished after the stop. It never
  /// reports for a stop before the first frame.
  static let finishDeadline: Duration = .seconds(3)

  private let selection: CaptureSelection
  private let cap: Duration
  private let onStart: @Sendable (Date) -> Void
  private let run: CaptureVideoRun

  /// `onStart` gets the time of the first frame, for the pill's elapsed time. `onEnd` runs
  /// at a stop, a discard or the cap, before the file is sealed, and as soon as macOS reports that
  /// the recording ended for any other reason. It may run more than once.
  init(
    _ selection: CaptureSelection, cap: Duration = VideoRecorder.cap,
    onStart: @escaping @Sendable (Date) -> Void, onEnd: @escaping @Sendable () -> Void
  ) {
    self.selection = selection
    self.cap = cap
    self.onStart = onStart
    run = CaptureVideoRun(onEnd: onEnd)
  }

  /// Ends the recording. Safe to call more than once and before the recording started.
  func stop() { run.stop() }

  /// Ends the recording and throws it away: `record` fails, so the file is deleted and the
  /// dictation pastes without it.
  func discard() { run.discard() }

  /// When `stop()` was first called, for the CAP-04 mark. Nil when macOS ended the recording,
  /// which then has no mark.
  var stoppedAt: HostTime? { run.stoppedAt }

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
    try await run.untilSealed(
      deadline: Self.finishDeadline,
      onStart: {
        let ms = HostTime.now().milliseconds(since: selectedAt)
        signposter.emitEvent("CAP-03", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
        onStart(.now)
        capTimer = Task { [cap] in
          try? await Task.sleep(for: cap)
          guard !Task.isCancelled else { return }
          logger.notice("Video reached its cap")
          self.stop()
        }
      },
      stopCapture: {
        do {
          try await stream.stopCapture()
        } catch {
          logger.error("Video stream did not stop: \(error, privacy: .private)")
        }
      })
    return .seconds(output.recordedDuration.seconds)
  }

  private func setUp() async throws -> (SCContentFilter, SCStreamConfiguration) {
    let (filter, sourceRect) = try await CaptureSource.filter(for: selection.target)
    let configuration = SCStreamConfiguration()
    configuration.showsCursor = true
    configuration.capturesAudio = false
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
    configuration.sourceRect = sourceRect
    let size = CaptureVideo.pixelSize(points: sourceRect.size, scale: CGFloat(filter.pointPixelScale))
    configuration.width = size.width
    configuration.height = size.height
    return (filter, configuration)
  }

  /// CAP-04: the stop request to the video sealed under its final name.
  static func sealed(since stoppedAt: HostTime) {
    let ms = HostTime.now().milliseconds(since: stoppedAt)
    signposter.emitEvent("CAP-04", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
  }

  func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
    run.hear(.started)
  }

  func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
    run.hear(.finished)
  }

  func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: any Error) {
    run.hear(.failed(error))
  }

  func stream(_ stream: SCStream, didStopWithError error: any Error) {
    switch (error as? SCStreamError)?.code {
    case .userStopped, .systemStoppedStream:
      logger.notice("macOS stopped the video stream: \(error, privacy: .private)")
      run.hear(.stop)
    default:
      run.hear(.failed(error))
    }
  }
}
