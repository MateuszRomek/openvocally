#if DEBUG
  import AppKit
  import DictationCore
  import Hotkeys
  import Overlay
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "capture-probe")

  /// Launch with `-captureProbe <file>` to drive the capture overlay from a file a script
  /// appends to, one command per line: `key` presses the Capture key, `s`, `v` and `esc` send
  /// those keys as the hotkey tap would, `move x y`, `down x y` and `up x y` act as the pointer in
  /// global top-left points. The real cursor never moves and nothing is captured: a Video pick
  /// shows only its red edge until the next `key`. Each key and pick is logged in full, since
  /// probe rects are not user content.
  @MainActor enum CaptureProbe {
    static var path: String? { UserDefaults.standard.string(forKey: "captureProbe") }
    static var isRequested: Bool { path != nil }

    static func run(_ overlay: CaptureOverlay) async {
      guard let path else { return }
      overlay.keyLabel = HotkeyBindings.defaults.trigger(for: .capture)?.label
      overlay.onStopVideo = { [weak overlay] in overlay?.endRecording() }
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

    private static let keys: [String: CaptureKey] = [
      "key": .capture, "s": .mode(.screenshot), "v": .mode(.video), "esc": .close,
    ]

    private static func perform(_ line: String, on overlay: CaptureOverlay) {
      let fields = line.split(separator: " ").map(String.init)
      guard let command = fields.first else { return }
      if let key = keys[command] {
        overlay.handle(key, at: .now())
        let windows = overlay.windowNumbers.map(String.init).joined(separator: ",")
        let displays = overlay.shownDisplays.map(String.init).joined(separator: ",")
        logger.notice(
          "probe \(command, privacy: .public) phase=\(String(describing: overlay.picker.phase), privacy: .public) displays=\(displays, privacy: .public) windows=\(windows, privacy: .public)"
        )
        return
      }
      guard fields.count == 3, let x = Double(fields[1]), let y = Double(fields[2]) else { return }
      let point = CGPoint(x: x, y: y)
      switch command {
      case "move": overlay.pointerMoved(to: point)
      case "down": overlay.pointerDown(at: point)
      case "up": overlay.pointerUp(at: point)
      default: break
      }
    }
  }
#endif
