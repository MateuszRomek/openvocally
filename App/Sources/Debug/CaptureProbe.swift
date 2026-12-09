#if DEBUG && FEATURE_CAPTURE
  import AppKit
  import DictationCore
  import Overlay
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "capture-probe")

  /// Launch with `-captureProbe <file>` to drive the capture toolbar from a file a script
  /// appends to, one command per line: `key` presses the Capture key (opens or closes the bar),
  /// `bar s|v|a|w|d|return|esc|cmd|nocmd` sends a bar key as the hotkey tap would, `move x y`,
  /// `down x y` and `up x y` act as the pointer in global top-left points, and `hide` closes. The real
  /// cursor never moves. Each pick and each shown overlay is logged in full, since probe
  /// windows and rects are not user content.
  @MainActor enum CaptureProbe {
    static var path: String? { UserDefaults.standard.string(forKey: "captureProbe") }
    static var isRequested: Bool { path != nil }

    static func run(_ toolbar: CaptureToolbar) async {
      let overlay = toolbar.overlay
      guard let path else { return }
      // `-captureProbeShareable YES` lets screencapture see the panels, for screenshots of the
      // overlay; without it a capture of a panel proves it is left out.
      overlay.excludedFromCapture = !UserDefaults.standard.bool(forKey: "captureProbeShareable")
      toolbar.onSelect = { selection in
        logger.notice("probe picked \(String(describing: selection), privacy: .public)")
      }
      var done = 0
      logger.notice("capture probe ready")
      while !Task.isCancelled {
        let lines = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
          .split(separator: "\n").map(String.init)
        for line in lines.dropFirst(done) { perform(line, on: toolbar) }
        done = max(done, lines.count)
        try? await Task.sleep(for: .milliseconds(50))
      }
    }

    private static let barKeys: [String: CaptureBarKey] = [
      "s": .mode(.screenshot), "v": .mode(.video), "a": .target(.area), "w": .target(.window),
      "d": .target(.display), "return": .confirm, "esc": .close, "cmd": .commandHeld(true),
      "nocmd": .commandHeld(false),
    ]

    private static func perform(_ line: String, on toolbar: CaptureToolbar) {
      let overlay = toolbar.overlay
      let fields = line.split(separator: " ").map(String.init)
      let point = fields.count == 3 ? CGPoint(x: Double(fields[1]) ?? 0, y: Double(fields[2]) ?? 0) : .zero
      switch fields.first {
      case "key":
        if toolbar.isShown { toolbar.close() } else { toolbar.open(pressedAt: .now()) }
        let windows = overlay.windowNumbers.map(String.init).joined(separator: ",")
        let displays = overlay.shownDisplays.map(String.init).joined(separator: ",")
        logger.notice(
          "probe bar shown=\(toolbar.isShown, privacy: .public) mode=\(toolbar.state.mode.rawValue, privacy: .public) target=\(toolbar.state.target.rawValue, privacy: .public) displays=\(displays, privacy: .public) windows=\(windows, privacy: .public)"
        )
      case "move": overlay.pointerMoved(to: point)
      case "down": overlay.pointerDown(at: point)
      case "up": overlay.pointerUp(at: point)
      case "bar":
        if fields.count == 2, let key = barKeys[fields[1]] { toolbar.handle(key) }
      case "hide": toolbar.close()
      default: break
      }
    }
  }
#endif
