import CoreGraphics
import DictationCore
import Foundation
import ScreenCaptureKit
import Synchronization

/// The shareable content of one overlay session and the content filter of a pick, shared by
/// screenshots and videos. Each keeps only its own stream configuration.
enum CaptureSource {
  enum Failure: Error {
    case targetGone
  }

  private static let cached = Mutex<Task<Snapshot, any Error>?>(nil)

  /// Starts the one shareable content query of an overlay session, so a pick does not wait
  /// for it. Each open replaces the last listing, and a display change closes the overlay, so a
  /// pick never reads a listing from before the change.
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

  /// The filter for `target` and the region of its display to keep. This whole app is left out,
  /// so windows it opens after the listing (the pill and overlay panels) stay out too.
  static func filter(for target: CaptureSelection.Target) async throws
    -> (filter: SCContentFilter, sourceRect: CGRect)
  {
    let content = try await content(for: target)
    guard let display = content.displays.first(where: { $0.displayID == target.display }) else {
      throw Failure.targetGone
    }
    let pid = ProcessInfo.processInfo.processIdentifier
    let own = content.applications.filter { $0.processID == pid }
    return (
      SCContentFilter(display: display, excludingApplications: own, exceptingWindows: []),
      target.rect.intersection(display.frame)
        .offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    )
  }

  /// The prefetched content, queried again when it misses the target's display.
  private static func content(for target: CaptureSelection.Target) async throws -> SCShareableContent {
    if let content = try? await cached.withLock({ $0 })?.value.content,
      content.displays.contains(where: { $0.displayID == target.display })
    {
      return content
    }
    let task = Task.detached { try await query() }
    cached.withLock { $0 = task }
    return try await task.value.content
  }
}
