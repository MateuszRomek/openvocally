#if FEATURE_CAPTURE
  import CoreGraphics
  import DictationCore
  import Foundation
  import ImageIO
  import ScreenCaptureKit
  import Synchronization
  import UniformTypeIdentifiers

  /// Takes one still of a capture overlay pick with ScreenCaptureKit, at the display's native
  /// pixels, without the cursor or any window of this app.
  enum Screenshotter {
    struct Shot: Sendable {
      let image: CGImage
      /// Where the image sits on screen, in global top-left points.
      let frame: CGRect
    }

    enum Failure: Error {
      case targetGone
      case encodingFailed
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

    /// Drops the overlay session's content, so the next session lists the screen afresh.
    static func discard() {
      cached.withLock { $0 = nil }
    }

    /// The prefetched content, queried again when it misses the target or a window to leave out,
    /// or when a picked window moved or resized since.
    private static func content(for target: CaptureSelection.Target, excluding: Set<CGWindowID>)
      async throws -> SCShareableContent
    {
      if let content = try? await cached.withLock({ $0 })?.value.content {
        let live = liveWindows(target)
        let served = target.isServed(
          byWindows: Dictionary(content.windows.map { ($0.windowID, $0.frame) }) { first, _ in first },
          displays: Set(content.displays.map(\.displayID)), liveFrame: live.frame,
          leavingOut: excluding.union(live.own))
        if served { return content }
      }
      let task = Task.detached { try await query() }
      cached.withLock { $0 = task }
      return try await task.value.content
    }

    /// This app's on-screen windows now, and the frame of a window target now.
    private static func liveWindows(_ target: CaptureSelection.Target)
      -> (own: Set<CGWindowID>, frame: CGRect?)
    {
      let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]] ?? []
      let pid = ProcessInfo.processInfo.processIdentifier
      var own: Set<CGWindowID> = []
      var frame: CGRect?
      for info in list {
        guard let id = info[kCGWindowNumber] as? CGWindowID else { continue }
        if info[kCGWindowOwnerPID] as? pid_t == pid { own.insert(id) }
        if case .window(id) = target, let bounds = info[kCGWindowBounds] as? NSDictionary {
          frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        }
      }
      return (own, frame)
    }

    /// `excluding` lists window numbers to leave out on top of this app's own windows, such as
    /// the overlay panels.
    @concurrent static func take(_ selection: CaptureSelection, excluding: [Int]) async throws -> Shot {
      let content = try await content(
        for: selection.target, excluding: Set(excluding.map(CGWindowID.init)))
      let pid = ProcessInfo.processInfo.processIdentifier
      let excluded = Set(excluding.map(CGWindowID.init))
      let own = content.windows.filter {
        excluded.contains($0.windowID) || $0.owningApplication?.processID == pid
      }
      let configuration = SCStreamConfiguration()
      configuration.showsCursor = false
      configuration.captureResolution = .best

      let filter: SCContentFilter
      let frame: CGRect
      switch selection.target {
      case .window(let id):
        guard let window = content.windows.first(where: { $0.windowID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(desktopIndependentWindow: window)
        frame = window.frame
      case .display(let id):
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(display: display, excludingWindows: own)
        frame = display.frame
      case .area(let rect, let id):
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(display: display, excludingWindows: own)
        frame = rect.intersection(display.frame)
        configuration.sourceRect = frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
      }
      let scale = CGFloat(filter.pointPixelScale)
      configuration.width = Int((frame.width * scale).rounded())
      configuration.height = Int((frame.height * scale).rounded())
      let image = try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: configuration)
      return Shot(image: image, frame: frame)
    }

    @concurrent static func png(_ image: CGImage) async throws -> Data {
      let data = NSMutableData()
      guard
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
      else { throw Failure.encodingFailed }
      CGImageDestinationAddImage(destination, image, nil)
      guard CGImageDestinationFinalize(destination) else { throw Failure.encodingFailed }
      return data as Data
    }
  }
#endif
