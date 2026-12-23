#if DEBUG
  import AVFoundation
  import AppKit
  import Dictation
  import DictationCore
  import Overlay
  import ScreenCaptureKit
  import Storage
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "dictation-harness")

  /// `-harnessScreenshots N` with a toggle scenario: once each run records, the harness opens
  /// the capture overlay N times, as the Capture key does, and drags an area of the main display
  /// each time, so each pick flashes and closes the overlay and the screenshots are saved with the
  /// run's transcript. `-harnessWholeDisplay YES` drags over the whole main display instead, so a
  /// screenshot covers the place of the pill. The pointer is simulated; the real cursor never moves.
  /// The pill shows every capture, as in a real dictation. `-harnessVideo YES` presses the key
  /// twice, drags over the whole main display and records it until the run stops;
  /// `-captureVideoCap S` shortens the cap. `-harnessVideos N` records N videos one after another in the same dictation: each but the last is stopped
  /// after two seconds, as the Capture key stops it.
  @MainActor final class HarnessScreenshots {
    static var count: Int { UserDefaults.standard.integer(forKey: "harnessScreenshots") }
    static var video: Bool { UserDefaults.standard.bool(forKey: "harnessVideo") }
    static var videos: Int { video ? max(1, UserDefaults.standard.integer(forKey: "harnessVideos")) : 0 }
    private static let stoppedVideoLength = Duration.seconds(2)
    static var isRequested: Bool { count > 0 || video }
    private static let spacing = Duration.milliseconds(600)

    private static var wholeDisplay: Bool { UserDefaults.standard.bool(forKey: "harnessWholeDisplay") }

    private let overlay = CaptureOverlay()
    private let live: LiveCaptures
    private let pipeline: DictationPipeline
    private var session: SessionID?
    private var picking: Task<Void, Never>?
    private var saves: Task<Void, Never>?

    init?(pipeline: DictationPipeline, pill: PillHost?) {
      guard Self.isRequested else { return nil }
      self.pipeline = pipeline
      let live = CaptureFeature.live(overlay: overlay, pill: pill, pipeline: pipeline)
      live.setEnabled(true)
      self.live = live
      let folder = CaptureStore.folder(in: AppData.directory)
      saves = Task { for await captures in pipeline.sessionCaptures { live.saved(captures, in: folder) } }
    }

    func observe(_ update: DictationUpdate) {
      live.follow(update.phase, of: update.session)
      guard case .recording(.toggle) = update.phase else {
        if update.phase != .starting(.toggle) { picking?.cancel() }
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
          pipeline.addVideo(to: session, source: "Synthetic") { url in
            try await Self.syntheticMP4(to: url)
          }
          try? await Task.sleep(for: Self.spacing)
        }
        for index in 0..<Self.count {
          try? await Task.sleep(for: Self.spacing)
          guard !Task.isCancelled else { return }
          logger.notice("harness synthetic screenshot \(index + 1, privacy: .public)")
          pipeline.addScreenshot(to: session, selectedAt: .now(), source: "Synthetic") { _ in
            try Self.syntheticPNG(index)
          }
        }
        return
      }
      let bounds = CGDisplayBounds(CGMainDisplayID())
      // Screenshots first: the last video records until the run stops, so nothing after it runs.
      let inset =
        Self.wholeDisplay ? CGVector.zero : CGVector(dx: bounds.width / 4, dy: bounds.height / 4)
      let area = CGPoint(x: bounds.minX + inset.dx, y: bounds.minY + inset.dy)
      let end = CGPoint(x: bounds.maxX - inset.dx, y: bounds.maxY - inset.dy)
      for index in 0..<Self.count {
        try? await Task.sleep(for: Self.spacing)
        guard !Task.isCancelled else { return }
        logger.notice("harness screenshot \(index + 1, privacy: .public)")
        press()
        await overlay.windowsLoaded()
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
          // After the cap the same press would open the overlay.
          if live.isRecordingVideo {
            logger.notice("harness video stopped")
            press()
          }
        }
        press()
        press()
        try? await Task.sleep(for: Self.spacing)
        guard !Task.isCancelled else { return }
        logger.notice("harness video picked")
        overlay.pointerDown(at: bounds.origin)
        overlay.pointerUp(at: CGPoint(x: bounds.maxX, y: bounds.maxY))
        try? await Task.sleep(for: Self.spacing)
      }
    }

    private func press() { live.handle(.capture, at: .now(), keyLabel: nil) }

    nonisolated static func syntheticPNG(_ index: Int) throws -> Data {
      let side = 160
      guard
        let bitmap = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
      else { throw CocoaError(.fileWriteUnknown) }
      // `setColor` draws nothing with a color from another color space than the bitmap's.
      let color = NSColor(deviceHue: Double(index) / 5, saturation: 0.7, brightness: 0.9, alpha: 1)
      for x in 0..<side {
        for y in 0..<side {
          bitmap.setColor(color, atX: x, y: y)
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
