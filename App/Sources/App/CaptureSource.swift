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

  /// The prefetched content, queried again when it misses the target's display.
  static func content(for target: CaptureSelection.Target) async throws -> SCShareableContent {
    if let content = try? await cached.withLock({ $0 })?.value.content,
      content.displays.contains(where: { $0.displayID == target.display })
    {
      return content
    }
    let task = Task.detached { try await query() }
    cached.withLock { $0 = task }
    return try await task.value.content
  }

  /// The filter for `target`, its frame in global points and the region of its display to keep.
  /// This whole app is left out, so windows it opens after the listing (the pill and overlay
  /// panels) stay out too.
  static func resolve(_ target: CaptureSelection.Target, in content: SCShareableContent)
    throws(Failure) -> (filter: SCContentFilter, frame: CGRect, sourceRect: CGRect?)
  {
    guard let display = content.displays.first(where: { $0.displayID == target.display }) else {
      throw .targetGone
    }
    let frame = target.rect.intersection(display.frame)
    return (
      filter(display, content), frame,
      frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
    )
  }

  private static func filter(_ display: SCDisplay, _ content: SCShareableContent) -> SCContentFilter {
    let pid = ProcessInfo.processInfo.processIdentifier
    let own = content.applications.filter { $0.processID == pid }
    return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
  }
}
