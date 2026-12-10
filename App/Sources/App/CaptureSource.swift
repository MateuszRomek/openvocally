#if FEATURE_CAPTURE
  import AppKit
  import CoreGraphics
  import DictationCore
  import Foundation
  import ScreenCaptureKit
  import Synchronization
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "capture")

  /// The shareable content of one overlay session and the content filter of a pick, shared by
  /// screenshots and videos. Each keeps only its own stream configuration.
  enum CaptureSource {
    enum Failure: Error {
      case targetGone
    }

    private static let cached = Mutex<Task<Snapshot, any Error>?>(nil)

    /// Starts the one shareable content query of an overlay session, so a pick does not wait
    /// for it.
    static func prefetch() {
      cached.withLock { $0 = Task.detached { try await query() } }
    }

    private struct Snapshot: @unchecked Sendable {  // allowed: SCShareableContent is an immutable snapshot
      let content: SCShareableContent
    }

    private static func query() async throws -> Snapshot {
      Snapshot(
        content: try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true))
    }

    /// The app or display a capture of `target` shows, for its caption, read from the window
    /// list at the pick. Window titles are never read.
    static func name(for target: CaptureSelection.Target) async -> String? {
      let list =
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[CFString: Any]] ?? []
      let pid = ProcessInfo.processInfo.processIdentifier
      let windows = list.compactMap { info -> CaptureWindow? in
        guard let id = info[kCGWindowNumber] as? CGWindowID, info[kCGWindowLayer] as? Int == 0,
          info[kCGWindowOwnerPID] as? pid_t != pid, info[kCGWindowAlpha] as? Double ?? 0 > 0,
          let bounds = info[kCGWindowBounds] as? NSDictionary,
          let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return nil }
        return CaptureWindow(id: id, frame: frame, app: info[kCGWindowOwnerName] as? String)
      }
      var displayNames: [CGDirectDisplayID: String] = [:]
      if case .display = target {
        displayNames = await MainActor.run {
          Dictionary(
            NSScreen.screens.compactMap { screen in
              (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
                .map { ($0, screen.localizedName) }
            }
          ) { first, _ in first }
        }
      }
      let name = target.sourceName(windows: windows) { displayNames[$0] }
      logger.debug("Capture source: \(name ?? "none", privacy: .private)")
      return name
    }

    /// Drops the overlay session's content, so the next session lists the screen afresh.
    static func discard() {
      cached.withLock { $0 = nil }
    }

    /// The prefetched content, queried again when it misses the target or when a picked window
    /// moved or resized since.
    static func content(for target: CaptureSelection.Target) async throws -> SCShareableContent
    {
      if let content = try? await cached.withLock({ $0 })?.value.content {
        let served = target.isServed(
          byWindows: Dictionary(content.windows.map { ($0.windowID, $0.frame) }) { first, _ in first },
          displays: Set(content.displays.map(\.displayID)), liveFrame: liveFrame(target))
        if served { return content }
      }
      let task = Task.detached { try await query() }
      cached.withLock { $0 = task }
      return try await task.value.content
    }

    /// The frame of a window target now; nil for a display or area, or a window that is gone.
    private static func liveFrame(_ target: CaptureSelection.Target) -> CGRect? {
      guard case .window(let id) = target,
        let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[CFString: Any]])?.first,
        info[kCGWindowNumber] as? CGWindowID == id, let bounds = info[kCGWindowBounds] as? NSDictionary
      else { return nil }
      return CGRect(dictionaryRepresentation: bounds as CFDictionary)
    }

    /// The filter for `target`, the target's frame in global points and, for an area, the
    /// region of its display to keep. A display or area leaves out this whole app, so windows it
    /// opens after the listing (the bar, pill and dimming panels) stay out too.
    static func resolve(_ target: CaptureSelection.Target, in content: SCShareableContent)
      throws(Failure) -> (filter: SCContentFilter, frame: CGRect, sourceRect: CGRect?)
    {
      switch target {
      case .window(let id):
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw .targetGone }
        return (SCContentFilter(desktopIndependentWindow: window), window.frame, nil)
      case .display(let id):
        let display = try display(id, in: content)
        return (filter(display, content), display.frame, nil)
      case .area(let rect, let id):
        let display = try display(id, in: content)
        let frame = rect.intersection(display.frame)
        return (
          filter(display, content), frame,
          frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        )
      }
    }

    private static func display(_ id: CGDirectDisplayID, in content: SCShareableContent) throws(Failure)
      -> SCDisplay
    {
      guard let display = content.displays.first(where: { $0.displayID == id }) else { throw .targetGone }
      return display
    }

    private static func filter(_ display: SCDisplay, _ content: SCShareableContent) -> SCContentFilter {
      let pid = ProcessInfo.processInfo.processIdentifier
      let own = content.applications.filter { $0.processID == pid }
      return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
    }
  }
#endif
