#if DEBUG && FEATURE_CAPTURE
  import AppKit
  import Dictation
  import DictationCore
  import Overlay
  import ScreenCaptureKit
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "dictation-harness")

  /// `-harnessScreenshots N` with a toggle scenario: once each run records, the harness shows
  /// the capture overlay in Screenshot mode and picks the main display N times through the same
  /// path as the Capture key, so each pick flashes in the overlay and the screenshots are saved
  /// with the run's transcript. The pointer is simulated; the real cursor never moves.
  @MainActor final class HarnessScreenshots {
    static var count: Int { UserDefaults.standard.integer(forKey: "harnessScreenshots") }
    private static let spacing = Duration.milliseconds(600)

    private let overlay = CaptureOverlay()
    private let pipeline: DictationPipeline
    private var session: SessionID?
    private var picking: Task<Void, Never>?

    init?(pipeline: DictationPipeline) {
      guard Self.count > 0 else { return nil }
      self.pipeline = pipeline
      overlay.excludedFromCapture = !UserDefaults.standard.bool(forKey: "captureProbeShareable")
    }

    func observe(_ update: DictationUpdate) {
      guard case .recording(.toggle) = update.phase else {
        if update.phase != .starting(.toggle) {
          picking?.cancel()
          overlay.dismiss()
        }
        return
      }
      guard let id = update.session, id != session else { return }
      session = id
      picking = Task { await pick(in: id) }
    }

    private func pick(in session: SessionID) async {
      overlay.onSelect = { [overlay, pipeline] selection in
        CaptureKey.shoot(selection, overlay: overlay, into: pipeline, session: session)
      }
      CaptureKey.advance(overlay, pressedAt: .now())
      let bounds = CGDisplayBounds(CGMainDisplayID())
      let area = CGPoint(x: bounds.midX - bounds.width / 4, y: bounds.midY - bounds.height / 4)
      let end = CGPoint(x: bounds.midX + bounds.width / 4, y: bounds.midY + bounds.height / 4)
      for index in 0..<Self.count {
        try? await Task.sleep(for: Self.spacing)
        guard !Task.isCancelled else { return }
        logger.notice("harness screenshot \(index + 1, privacy: .public)")
        overlay.pointerDown(at: area)
        overlay.pointerUp(at: end)
        if let folder = UserDefaults.standard.string(forKey: "harnessOverlayShots") {
          await Self.shootScreen(to: URL(filePath: folder).appending(path: "flash-\(index + 1).png"))
          try? await Task.sleep(for: Self.spacing / 2)
          await Self.shootScreen(to: URL(filePath: folder).appending(path: "after-\(index + 1).png"))
        }
      }
    }

    /// `-harnessOverlayShots <folder>` with `-captureProbeShareable YES`: the main display with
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
