#if DEBUG
  import CoreGraphics
  import DictationCore
  import Foundation
  import Overlay
  import Synchronization
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "overlay-demo")

  /// A dictation that never ends, with captures and a video, on the real pill and capture overlay.
  /// It logs every request and where the shapes are drawn, in global top-left points, so a script
  /// can aim a pointer and check what it hit.
  @MainActor final class PillPlayground {
    private final class FakeVideo: CaptureRecording {
      private let end: @Sendable (_ isKept: Bool) -> Void
      init(_ end: @escaping @Sendable (_ isKept: Bool) -> Void) { self.end = end }
      func stop() { end(true) }
      func discard() { end(false) }
    }

    private static let rest = Duration.seconds(3)

    private let pill: NotchHost
    private let overlay = CaptureOverlay()
    private let folder = FileManager.default.temporaryDirectory.appending(
      path: "pill-playground", directoryHint: .isDirectory)
    private var live: LiveCaptures?
    private var captures: [DictationCore.ScreenCapture] = []
    private var made = 0

    init(_ pill: NotchHost) { self.pill = pill }

    /// `-playgroundRelease FILE`: once FILE exists, the dictation is let go and waits for its text.
    private var isReleased: Bool {
      UserDefaults.standard.string(forKey: "playgroundRelease").map(FileManager.default.fileExists) ?? false
    }

    func run(underOverlay: Bool) async {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let live = LiveCaptures(
        overlay: overlay, pill: pill,
        taker: .init(
          shoot: { [weak self] _, _ in
            logger.notice("playground shot")
            self?.add(isVideo: false)
          },
          record: { [weak self] _, _, onStart, _ in
            logger.notice("playground video started")
            onStart(.now)
            return FakeVideo { isKept in
              logger.notice("playground video \(isKept ? "stopped" : "discarded", privacy: .public)")
              guard isKept else { return }
              Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self?.add(isVideo: true)
              }
            }
          },
          remove: { [weak self] fileName, _ in
            guard let self else { return }
            let row = captures.firstIndex { $0.fileName == fileName } ?? -1
            captures.removeAll { $0.fileName == fileName }
            logger.notice(
              "playground removed row \(row + 1, privacy: .public), \(self.captures.count, privacy: .public) left"
            )
            report()
          }))
      self.live = live
      live.setEnabled(true)
      live.follow(.recording(.toggle), of: .synthetic(1))
      pill.show(.recording(.toggle))
      if underOverlay {
        live.handle(.capture, at: .now(), keyLabel: "⌥S")
        logger.notice("playground overlay up")
      }
      var emptyFor = Self.rest
      var idleFor = Duration.zero
      var logged = ""
      let step = Duration.milliseconds(50)
      while !Task.isCancelled {
        if isReleased {
          live.follow(.transcribing, of: .synthetic(1))
          pill.show(.transcribing)
          logger.notice("playground released")
          return
        }
        pill.meter(loudness: 0.7)
        emptyFor = captures.isEmpty ? emptyFor + step : .zero
        idleFor = live.isRecordingVideo ? .zero : idleFor + step
        if emptyFor >= Self.rest { for _ in 0..<3 { add(isVideo: false) } }
        // A pick would close the overlay, and the video of the first scenario covers the rest.
        if !underOverlay, idleFor >= Self.rest {
          overlay.onSelect(CaptureSelection(mode: .video, target: .init(.zero, display: CGMainDisplayID())))
        }
        let shapes = pill.shownShapes
        let line = "pill \(Self.text(shapes.pill)) drop \(Self.text(shapes.drop))"
        if line != logged {
          logged = line
          logger.notice("playground shapes \(line, privacy: .public)")
        }
        try? await Task.sleep(for: step)
      }
    }

    private func add(isVideo: Bool) {
      made += 1
      let name = "playground-\(made).png"
      try? HarnessScreenshots.syntheticPNG(made).write(to: folder.appending(path: name))
      captures.append(
        .synthetic(name, video: isVideo ? .seconds(4) : nil, source: isVideo ? nil : "Capture \(made)"))
      report()
    }

    private func report() { live?.saved(captures, in: folder) }

    private static func text(_ rect: CGRect?) -> String {
      guard let rect else { return "none" }
      return [rect.minX, rect.minY, rect.width, rect.height].map { String(Int($0.rounded())) }
        .joined(separator: ",")
    }
  }
#endif
