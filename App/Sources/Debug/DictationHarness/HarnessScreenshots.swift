#if DEBUG && FEATURE_CAPTURE
  import AVFoundation
  import AppKit
  import Dictation
  import DictationCore
  import Overlay
  import OverlayCore
  import ScreenCaptureKit
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "dictation-harness")

  /// `-harnessScreenshots N` with a toggle scenario: once each run records, the harness opens
  /// the capture toolbar N times in Screenshot and Area, as the Capture key does, and drags an
  /// area of the main display each time, so each pick flashes and closes the bar and the
  /// screenshots are saved with the run's transcript. The pointer is simulated; the real cursor
  /// never moves. `-harnessVideo YES` first opens it in Video and Display, clicks the main display
  /// and records it until the run stops; `-captureVideoCap S` shortens the cap. `-harnessVideos N`
  /// records N videos one after another in the same dictation: each but the last is stopped
  /// after two seconds, as the Capture key stops it.
  @MainActor final class HarnessScreenshots {
    static var count: Int { UserDefaults.standard.integer(forKey: "harnessScreenshots") }
    static var video: Bool { UserDefaults.standard.bool(forKey: "harnessVideo") }
    static var videos: Int { video ? max(1, UserDefaults.standard.integer(forKey: "harnessVideos")) : 0 }
    private static let stoppedVideoLength = Duration.seconds(2)
    static var isRequested: Bool { count > 0 || video }
    private static let spacing = Duration.milliseconds(600)

    private let toolbar = CaptureToolbar(memory: HarnessScreenshots.scratchMemory())
    private var overlay: CaptureOverlay { toolbar.overlay }
    private let pipeline: DictationPipeline
    private var session: SessionID?
    private var picking: Task<Void, Never>?
    private var recorder: VideoRecorder?

    /// A fresh Screenshot and Area bar each run that never touches the app's own settings.
    private static func scratchMemory() -> CaptureBarMemory {
      let suite = "com.openvocally.app.debug.harness-capture-bar"
      let defaults = UserDefaults(suiteName: suite) ?? .standard
      defaults.removePersistentDomain(forName: suite)
      return CaptureBarMemory(defaults)
    }

    init?(pipeline: DictationPipeline) {
      guard Self.isRequested else { return nil }
      self.pipeline = pipeline
    }

    func observe(_ update: DictationUpdate) {
      guard case .recording(.toggle) = update.phase else {
        if update.phase != .starting(.toggle) {
          picking?.cancel()
          overlay.endRecording()
          toolbar.close()
          recorder?.stop()
          recorder = nil
        }
        return
      }
      guard let id = update.session, id != session else { return }
      session = id
      picking = Task { await pick(in: id) }
    }

    /// `-harnessSyntheticShots YES`: each pick saves a generated PNG through the same pipeline
    /// path instead of taking the screen, and `-harnessVideo YES` first records a generated
    /// one-second MP4 through the video path. A VM guest has no one to answer the
    /// ScreenCaptureKit prompt, and the paste needs only sealed files.
    private static var synthetic: Bool { UserDefaults.standard.bool(forKey: "harnessSyntheticShots") }

    private func pick(in session: SessionID) async {
      if Self.synthetic {
        for index in 0..<Self.videos {
          logger.notice("harness synthetic video \(index + 1, privacy: .public)")
          pipeline.addVideo(to: session, source: Self.mainDisplayName) { url in
            try await Self.syntheticMP4(to: url)
          }
          try? await Task.sleep(for: Self.spacing)
        }
        for index in 0..<Self.count {
          try? await Task.sleep(for: Self.spacing)
          guard !Task.isCancelled else { return }
          logger.notice("harness synthetic screenshot \(index + 1, privacy: .public)")
          pipeline.addScreenshot(to: session, selectedAt: .now(), source: Self.mainDisplayName) { _ in
            try Self.syntheticPNG(index)
          }
        }
        return
      }
      let bounds = CGDisplayBounds(CGMainDisplayID())
      toolbar.onSelect = { [weak self, overlay, pipeline] selection in
        guard selection.mode == .video else {
          CaptureFeature.shoot(selection, overlay: overlay, into: pipeline, session: session)
          return
        }
        overlay.holdRecording()
        logger.notice("harness video picked")
        self?.recorder = CaptureFeature.record(
          selection, into: pipeline, session: session,
          onStart: { _ in logger.notice("harness video started") },
          onEnd: { [weak self] in
            logger.notice("harness video ended")
            Task { @MainActor in
              self?.recorder = nil
              self?.overlay.endRecording()
            }
          })
      }
      // Screenshots first: the last video records until the run stops, so nothing after it runs.
      let area = CGPoint(x: bounds.midX - bounds.width / 4, y: bounds.midY - bounds.height / 4)
      let end = CGPoint(x: bounds.midX + bounds.width / 4, y: bounds.midY + bounds.height / 4)
      for index in 0..<Self.count {
        try? await Task.sleep(for: Self.spacing)
        guard !Task.isCancelled else { return }
        logger.notice("harness screenshot \(index + 1, privacy: .public)")
        toolbar.open(pressedAt: .now())
        toolbar.handle(.mode(.screenshot))
        toolbar.handle(.target(.area))
        overlay.pointerDown(at: area)
        overlay.pointerUp(at: end)
        if let folder = UserDefaults.standard.string(forKey: "harnessOverlayShots") {
          await Self.shootScreen(to: URL(filePath: folder).appending(path: "flash-\(index + 1).png"))
          try? await Task.sleep(for: Self.spacing / 2)
          await Self.shootScreen(to: URL(filePath: folder).appending(path: "after-\(index + 1).png"))
        }
      }
      for index in 0..<Self.videos {
        if index > 0 {
          try? await Task.sleep(for: Self.stoppedVideoLength)
          guard !Task.isCancelled else { return }
          logger.notice("harness video stopped")
          recorder?.stop()
          while recorder != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        }
        toolbar.open(pressedAt: .now())
        toolbar.handle(.mode(.video))
        toolbar.handle(.target(.display))
        try? await Task.sleep(for: Self.spacing)
        guard !Task.isCancelled else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        overlay.pointerDown(at: center)
        overlay.pointerUp(at: center)
        try? await Task.sleep(for: Self.spacing)
      }
    }

    /// Names the synthetic captures by the main display, through the app's own source rule.
    private nonisolated static let mainDisplayName: @Sendable () async -> String? = {
      await CaptureSource.name(for: .display(CGMainDisplayID()))
    }

    private nonisolated static func syntheticPNG(_ index: Int) throws -> Data {
      let side = 160
      guard
        let bitmap = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
      else { throw CocoaError(.fileWriteUnknown) }
      let hue = Double(index) / 5
      for x in 0..<side {
        for y in 0..<side {
          bitmap.setColor(NSColor(hue: hue, saturation: 0.7, brightness: 0.9, alpha: 1), atX: x, y: y)
        }
      }
      guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
      }
      return data
    }

    /// A valid one-second H.264 MP4 of a single flat color, 64 by 64 pixels.
    @concurrent private static func syntheticMP4(to url: URL) async throws -> Duration {
      let side = 64
      let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
      let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
          AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: side, AVVideoHeightKey: side,
        ])
      let adaptor = AVAssetWriterInputPixelBufferAdaptor(
        assetWriterInput: input,
        sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
      writer.add(input)
      guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
      writer.startSession(atSourceTime: .zero)
      for frame in 0...10 {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, side, side, kCVPixelFormatType_32BGRA, nil, &buffer)
        guard let buffer else { throw CocoaError(.fileWriteUnknown) }
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer), 0x80, CVPixelBufferGetDataSize(buffer))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
      }
      input.markAsFinished()
      await writer.finishWriting()
      guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
      return .seconds(1)
    }

    /// `-harnessOverlayShots <folder>`: the main display with
    /// the overlay on it, once during a pick's flash and once after it.
    @concurrent private static func shootScreen(to url: URL) async {
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
          return
        }
        let configuration = SCStreamConfiguration()
        configuration.width = display.width
        configuration.height = display.height
        let image = try await SCScreenshotManager.captureImage(
          contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration
        )
        try await Screenshotter.png(image).write(to: url)
      } catch {
        logger.error("Overlay shot failed: \(String(describing: error), privacy: .private)")
      }
    }
  }
#endif
