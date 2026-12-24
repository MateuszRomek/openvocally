import AppKit

/// Hears every pointer move, over this app's windows and over any other, but only while it runs.
///
/// A window takes the pointer over its whole frame or not at all, so the pill's panel takes it only
/// while the pointer is on a drawn shape. A panel that ignores the pointer never hears it arrive,
/// which is why the moves come from here.
@MainActor final class PointerWatch {
  private static let events: NSEvent.EventTypeMask = [
    .mouseMoved, .leftMouseUp, .rightMouseUp, .otherMouseUp,
  ]

  private var monitors: [Any] = []

  var isRunning: Bool { !monitors.isEmpty }

  func start(_ onMove: @escaping @MainActor () -> Void) {
    guard monitors.isEmpty else { return }
    let others = NSEvent.addGlobalMonitorForEvents(matching: Self.events) { _ in
      MainActor.assumeIsolated { onMove() }
    }
    let own = NSEvent.addLocalMonitorForEvents(matching: Self.events) { event in
      MainActor.assumeIsolated { onMove() }
      return event
    }
    monitors = [others, own].compactMap(\.self)
  }

  func stop() {
    for monitor in monitors { NSEvent.removeMonitor(monitor) }
    monitors = []
  }
}

/// Hears the pointer over a panel that takes it. The monitors alone would miss it there, because
/// AppKit sends a panel that is never key no moves without a tracking area.
final class PointerRelay: NSResponder {
  private let onMove: @MainActor () -> Void
  private var area: NSTrackingArea?

  init(_ onMove: @escaping @MainActor () -> Void) {
    self.onMove = onMove
    super.init()
  }

  required init?(coder: NSCoder) { nil }

  func follow(_ isOn: Bool, in view: NSView) {
    guard isOn != (area != nil) else { return }
    if let area { view.removeTrackingArea(area) }
    area = nil
    guard isOn else { return }
    let area = NSTrackingArea(
      rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
    view.addTrackingArea(area)
    self.area = area
  }

  override func mouseEntered(with event: NSEvent) {
    // The capture overlay under the pill sets a crosshair.
    NSCursor.arrow.set()
    onMove()
  }
  override func mouseMoved(with event: NSEvent) { onMove() }
  override func mouseExited(with event: NSEvent) { onMove() }
}
