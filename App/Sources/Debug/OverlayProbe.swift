#if DEBUG
  import AppKit
  import DictationCore
  import Overlay
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "overlay-demo")

  /// Launch with `-overlayProbe <file>` to drive the overlay from a file a script rewrites:
  /// `<x> <y> <shown>`, the pointer in global screen points and 1 to show recording or 0 to
  /// hide. The overlay follows that pointer instead of the real cursor, so a script can aim
  /// at any display, virtual ones included, without moving the user's cursor.
  @MainActor enum OverlayProbe {
    static var pointer = NSEvent.mouseLocation

    static var path: String? { UserDefaults.standard.string(forKey: "overlayProbe") }
    static var isRequested: Bool {
      if NotchProbe.path != nil { return true }
      return path != nil
    }

    static func run(_ overlay: NotchHost) async {
      if NotchProbe.path != nil {
        await NotchProbe.run(overlay)
        return
      }
      guard let path else { return }
      var shown = false
      logger.info("probe ready")
      while !Task.isCancelled {
        let fields = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
          .split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
        if fields.count == 3 {
          pointer = CGPoint(x: fields[0], y: fields[1])
          let wanted = fields[2] == 1
          if wanted != shown {
            shown = wanted
            logger.info("probe shown \(wanted, privacy: .public)")
            OverlayDemo.show(wanted ? .recording(.toggle) : .idle, on: overlay)
          }
        }
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
  }

  /// Launch with `-notchProbe <file>` to show one pill scene at a time from a file a script
  /// rewrites: `<x> <y> <scene>`, the pointer in global screen points and a scene name from
  /// `phases` or `sample`. Once the scene has settled it logs the display and the panel's window number,
  /// so the script can capture that panel alone.
  @MainActor enum NotchProbe {
    static var path: String? { UserDefaults.standard.string(forKey: "notchProbe") }

    private static let failures: [(String, DictationFailureReason)] = [
      ("microphonePermissionDenied", .microphonePermissionDenied),
      ("noInputDevice", .captureError(.noInputDevice)),
      ("startTimedOut", .captureError(.startTimedOut)),
      ("stopTimedOut", .captureError(.stopTimedOut)),
      ("deviceLost", .captureError(.deviceLost)),
      ("captureFailed", .captureError(.captureFailed)),
      ("transcriptionError", .transcriptionError),
      ("noSpeech", .noSpeech),
      ("modelNotInstalled", .modelNotInstalled),
      ("pasteNotSupported", .pasteNotSupported),
      ("pastePermissionDenied", .pastePermissionDenied),
      ("pasteRuntimeError", .pasteRuntimeError),
      ("nothingToPaste", .nothingToPaste),
      ("manualPasteExpired", .manualPasteExpired),
    ]

    /// Each scene's phases from idle. A notice follows a recording, the way it arrives.
    static func phases(_ scene: String) -> [DictationPhase]? {
      switch scene {
      case "hidden": return []
      case "connecting", "starting": return [.starting(.pushToTalk)]
      case "recording": return [.recording(.toggle)]
      case "stopping": return [.recording(.toggle), .stopping]
      case "transcribing": return [.recording(.toggle), .transcribing]
      case "pasting": return [.recording(.toggle), .pasting]
      case "complete": return [.recording(.toggle), .complete]
      case "manual-paste":
        let until = HostTime.now().advanced(by: DictationMachine.manualPasteWindow)
        return [.recording(.toggle), .awaitingManualPaste(until: until)]
      default:
        return failures.first { "failed-\($0.0)" == scene }.map { [.recording(.toggle), .failed($0.1)] }
      }
    }

    /// Captures, an open list or a video, named after the Design Gallery's samples in lower case
    /// with dashes: `six-listed`, `video-hovered`.
    static func sample(_ scene: String) -> PillSample? {
      (PillSample.video + PillSample.drop).first { sample in
        sample.id.lowercased().split { !$0.isLetter }.joined(separator: "-") == scene
      }
    }

    static func run(_ overlay: NotchHost) async {
      guard let path else { return }
      var current: [String] = []
      var meter: Task<Void, Never>?
      logger.info("notch probe ready")
      while !Task.isCancelled {
        let fields = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "")
          .split(whereSeparator: \.isWhitespace).map(String.init)
        if fields.count == 3, let x = Double(fields[0]), let y = Double(fields[1]), fields != current {
          let scene = fields[2]
          let phases = phases(scene)
          let sample = sample(scene)
          current = fields
          guard phases != nil || sample != nil else { continue }
          meter?.cancel()
          OverlayProbe.pointer = CGPoint(x: x, y: y)
          overlay.show(.idle)
          try? await Task.sleep(for: .milliseconds(400))
          for phase in phases ?? [] { overlay.show(phase) }
          if let sample { overlay.show(sample) }
          if scene == "recording" || sample != nil {
            let bands = scene == "video-silence" ? [] : bands
            meter = Task {
              while !Task.isCancelled {
                overlay.meter(bands: bands, level: bands.max() ?? 0)
                try? await Task.sleep(for: .milliseconds(50))
              }
            }
          }
          let settle = ["connecting": 1000, "starting": 150, "video-silence": 1500][scene] ?? 600
          try? await Task.sleep(for: .milliseconds(settle))
          let shown = overlay.shownPanel
          let drawn = overlay.drawnDisplays.map(String.init).joined(separator: ",")
          logger.info(
            """
            notch probe shown \(scene, privacy: .public) display \(shown.map { String($0.display) } ?? "none", privacy: .public) \
            drawn \(drawn.isEmpty ? "none" : drawn, privacy: .public) \
            window \(shown.map { String($0.window) } ?? "none", privacy: .public)
            """)
        }
        try? await Task.sleep(for: .milliseconds(50))
      }
    }

    private static let bands: [Float] = (0..<20).map { band in
      Float(max(0.05, 0.9 - abs(Double(band) - 9.5) / 11))
    }
  }
#endif
