#if DEBUG && FEATURE_CAPTURE
  import AppKit
  import DictationCore
  import Overlay
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "capture-probe")

  /// Launch with `-captureProbe <file>` to drive the capture overlay from a file a script
  /// appends to, one command per line: `key` presses the Capture key, `move x y`, `down x y` and
  /// `up x y` act as the pointer in global top-left points, and `hide` dismisses. The real
  /// cursor never moves. Each pick and each shown overlay is logged in full, since probe
  /// windows and rects are not user content.
  @MainActor enum CaptureProbe {
    static var path: String? { UserDefaults.standard.string(forKey: "captureProbe") }
    static var isRequested: Bool { path != nil }

    static func run(_ overlay: CaptureOverlay) async {
      guard let path else { return }
      // `-captureProbeShareable YES` lets screencapture see the panels, for screenshots of the
      // overlay; without it a capture of a panel proves it is left out.
      overlay.excludedFromCapture = !UserDefaults.standard.bool(forKey: "captureProbeShareable")
      overlay.onSelect = { selection in
        logger.notice("probe picked \(String(describing: selection), privacy: .public)")
      }
      var done = 0
      logger.notice("capture probe ready")
      while !Task.isCancelled {
        let lines = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
          .split(separator: "\n").map(String.init)
        for line in lines.dropFirst(done) { perform(line, on: overlay) }
        done = max(done, lines.count)
        try? await Task.sleep(for: .milliseconds(50))
      }
    }

    private static func perform(_ line: String, on overlay: CaptureOverlay) {
      let fields = line.split(separator: " ").map(String.init)
      let point = fields.count == 3 ? CGPoint(x: Double(fields[1]) ?? 0, y: Double(fields[2]) ?? 0) : .zero
      switch fields.first {
      case "key":
        overlay.advance(pressedAt: .now())
        let windows = overlay.windowNumbers.map(String.init).joined(separator: ",")
        let displays = overlay.shownDisplays.map(String.init).joined(separator: ",")
        logger.notice(
          "probe step \(String(describing: overlay.step), privacy: .public) displays=\(displays, privacy: .public) windows=\(windows, privacy: .public)"
        )
      case "move": overlay.pointerMoved(to: point)
      case "down": overlay.pointerDown(at: point)
      case "up": overlay.pointerUp(at: point)
      case "hide": overlay.dismiss()
      default: break
      }
    }
  }
#endif
