import AppKit
import DesignSystem
import DictationCore
import OverlayCore
import SwiftUI
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "capture")
private let signposter = OSSignposter(subsystem: "com.openvocally.app", category: "latency")

/// The Capture key's overlay: one dimming panel per display that rings the dragged area, with
/// the mode in a label at the pointer. After a Video pick only a red edge round the recorded
/// area stays, until the video ends. The panels never become key: the keys come from the hotkey
/// tap through `handle`, so the app being dictated into keeps the keyboard.
@MainActor public final class CaptureOverlay {
  /// Each pick in the overlay.
  public var onSelect: (CaptureSelection) -> Void = { _ in }
  /// The Capture key, while a video records.
  public var onStopVideo: () -> Void = {}
  /// The overlay went up or down: the hotkey tap takes its keys only while it is up.
  public var onShownChange: (Bool) -> Void = { _ in }
  /// The dimming panels are gone. After a screenshot this follows the pick's flash.
  public var onDismiss: () -> Void = {}
  /// The Capture key's binding, shown at the pointer.
  public var keyLabel: String?
  public private(set) var picker = CapturePicker()

  private var panels: [CGDirectDisplayID: (panel: NSPanel, model: ScrimModel)] = [:]
  /// The displays the panels were laid out for, in global top-left points.
  private var displays: [CGDirectDisplayID: CGRect] = [:]
  /// Front to back, to name an area's source.
  private var windows: [CaptureWindow] = []
  private var isDimmed = false
  private var windowLoad: Task<Void, Never>?
  private var screenWatch: Task<Void, Never>?
  private var flashEnd: Task<Void, Never>?

  public init() {}

  /// The window numbers of the panels on screen.
  public var windowNumbers: [Int] { panels.values.map { $0.panel.windowNumber } }

  /// The displays a panel covers now.
  public var shownDisplays: [CGDirectDisplayID] { panels.keys.sorted() }

  /// `pressedAt` is the key's press, the start of CAP-01.
  public func handle(_ key: CaptureKey, at pressedAt: HostTime) {
    switch picker.handle(key) {
    case .none: break
    case .open: open(pressedAt: pressedAt)
    case .show(let mode):
      for entry in panels.values { entry.model.edge = Self.edge(mode) }
      logger.notice("Capture overlay \(mode.rawValue, privacy: .public)")
    case .close: dismiss()
    case .stopVideo: onStopVideo()
    }
  }

  /// Takes every panel down, a video's red edge included, and drops a drag in progress. Safe to
  /// call when nothing is shown.
  public func dismiss() {
    picker.reset()
    takeDown()
    onShownChange(false)
  }

  /// The video ended: its red edge goes.
  public func endRecording() {
    if picker.phase == .recording { dismiss() }
  }

  /// Returns once the window list a pick names its source from has loaded.
  public func windowsLoaded() async {
    await windowLoad?.value
  }

  private func open(pressedAt: HostTime) {
    takeDown()
    isDimmed = true
    displays = Self.currentDisplays()
    let pointer = Self.topLeft(NSEvent.mouseLocation)
    for (id, bounds) in displays {
      let model = ScrimModel()
      model.keyLabel = keyLabel
      model.follow(pointer, drag: nil, in: bounds)
      present(model, on: id, takesPointer: true)
    }
    NSCursor.crosshair.set()
    let ms = HostTime.now().milliseconds(since: pressedAt)
    signposter.emitEvent("CAP-01", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
    logger.notice("Capture overlay opened")
    watchScreens()
    let pid = ProcessInfo.processInfo.processIdentifier
    windowLoad = Task {
      let windows = await Self.windows(excluding: pid)
      if !Task.isCancelled { self.windows = windows }
    }
    onShownChange(true)
  }

  private func takeDown() {
    windowLoad?.cancel()
    screenWatch?.cancel()
    flashEnd?.cancel()
    for entry in panels.values { entry.panel.orderOut(nil) }
    panels = [:]
    windows = []
    guard isDimmed else { return }
    isDimmed = false
    NSCursor.arrow.set()
    onDismiss()
  }

  public func pointerMoved(to point: CGPoint) {
    guard case .picking = picker.phase else { return }
    let drag = picker.drag(to: point)
    for (id, entry) in panels {
      guard let bounds = displays[id] else { continue }
      entry.model.follow(point, drag: drag, in: bounds)
    }
    NSCursor.crosshair.set()
  }

  public func pointerDown(at point: CGPoint) {
    picker.pointerDown(at: point)
  }

  public func pointerUp(at point: CGPoint) {
    if let selection = picker.pointerUp(at: point, displays: displays) {
      picked(selection)
    } else {
      pointerMoved(to: point)
    }
  }

  private func picked(_ selection: CaptureSelection) {
    var selection = selection
    selection.source = selection.target.sourceName(windows: windows)
    logger.debug("Capture source: \(selection.source ?? "none", privacy: .private)")
    logger.notice("Capture picked: \(selection.mode.rawValue, privacy: .public)")
    switch selection.mode {
    case .screenshot: flash(selection.target)
    case .video:
      takeDown()
      showEdge(selection.target)
    }
    onSelect(selection)
    onShownChange(false)
  }

  /// Confirms a screenshot at once, before it is taken, then the panels go. They are left out
  /// of every capture, so the flash never shows in one.
  private func flash(_ target: CaptureSelection.Target) {
    for (id, entry) in panels {
      entry.model.pointer = nil
      entry.model.area = nil
      if id == target.display { entry.model.flash = local(target) }
    }
    flashEnd = Task {
      try? await Task.sleep(for: CaptureStyle.pickCloseDelay)
      if !Task.isCancelled { takeDown() }
    }
  }

  /// The red edge round a recorded area, with no dim and the pointer passing through.
  private func showEdge(_ target: CaptureSelection.Target) {
    let model = ScrimModel()
    model.dimmed = false
    model.edge = .video
    model.area = local(target)
    present(model, on: target.display, takesPointer: false)
    watchScreens(edge: (target.display, model))
  }

  private func local(_ target: CaptureSelection.Target) -> CGRect {
    let origin = displays[target.display]?.origin ?? .zero
    return target.rect.offsetBy(dx: -origin.x, dy: -origin.y)
  }

  private func present(_ model: ScrimModel, on id: CGDirectDisplayID, takesPointer: Bool) {
    guard let screen = NSScreen.screens.first(where: { $0.displayID == id }) else { return }
    let panel = NonActivatingPanel.overlay(size: screen.frame.size)
    panel.ignoresMouseEvents = !takesPointer
    panel.acceptsMouseMovedEvents = takesPointer
    let view = PointerView(overlay: self)
    let host = NSHostingView(rootView: ScrimHost(model: model))
    host.frame = view.bounds
    host.autoresizingMask = [.width, .height]
    view.addSubview(host)
    panel.contentView = view
    panel.setFrame(screen.frame, display: false)
    panel.orderFrontRegardless()
    panel.displayIfNeeded()
    panels[id] = (panel, model)
  }

  /// A display that comes, goes or moves closes the overlay. A video's edge follows its display
  /// instead, since the recording goes on. The notification also comes for changes that move no
  /// display, such as the Dock's size; those are ignored.
  private func watchScreens(edge: (display: CGDirectDisplayID, model: ScrimModel)? = nil) {
    screenWatch = Task {
      for await _ in NotificationCenter.default.notifications(
        named: NSApplication.didChangeScreenParametersNotification)
      {
        guard !Task.isCancelled else { return }
        let current = Self.currentDisplays()
        guard current != displays else { continue }
        guard let edge else { return dismiss() }
        displays = current
        panels.removeValue(forKey: edge.display)?.panel.orderOut(nil)
        present(edge.model, on: edge.display, takesPointer: false)
      }
    }
  }

  private static func edge(_ mode: CaptureMode) -> CaptureStyle.Edge {
    mode == .video ? .video : .screenshot
  }

  private static func currentDisplays() -> [CGDirectDisplayID: CGRect] {
    let ids = NSScreen.screens.compactMap(\.displayID)
    return Dictionary(ids.map { ($0, CGDisplayBounds($0)) }) { first, _ in first }
  }

  /// AppKit's bottom-left screen point in global top-left points, as CoreGraphics uses.
  fileprivate static func topLeft(_ point: CGPoint) -> CGPoint {
    CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
  }

  /// Ordinary app windows on screen, front to back, without this app's own. Frames and owner
  /// app names need no Screen Recording permission; only titles do, and they are not read.
  @concurrent private nonisolated static func windows(excluding pid: pid_t) async -> [CaptureWindow] {
    guard
      let list = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]]
    else { return [] }
    return list.compactMap { info in
      guard (info[kCGWindowLayer as String] as? Int) == 0,
        (info[kCGWindowOwnerPID as String] as? pid_t) != pid,
        (info[kCGWindowAlpha as String] as? Double ?? 0) > 0,
        let bounds = info[kCGWindowBounds as String] as? NSDictionary,
        let frame = CGRect(dictionaryRepresentation: bounds)
      else { return nil }
      return CaptureWindow(frame: frame, app: info[kCGWindowOwnerName as String] as? String)
    }
  }
}

/// What one display's panel shows, in the panel's own top-left points.
@MainActor @Observable private final class ScrimModel {
  var edge = CaptureStyle.Edge.screenshot
  var dimmed = true
  var area: CGRect?
  var tooSmall = false
  /// nil while the pointer is on another display.
  var pointer: CGPoint?
  var keyLabel: String?
  var flash: CGRect?

  func follow(_ point: CGPoint, drag: CaptureDrag?, in bounds: CGRect) {
    pointer =
      bounds.contains(point) ? CGPoint(x: point.x - bounds.minX, y: point.y - bounds.minY) : nil
    area = drag?.area.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
    tooSmall = drag?.isTooSmall ?? false
  }
}

/// Two layers that each read only their own values, so a pointer move without a drag never
/// redraws the full-display scrim.
private struct ScrimHost: View {
  let model: ScrimModel
  var body: some View {
    ZStack {
      ScrimLayer(model: model)
      PointerLayer(model: model)
    }
    .allowsHitTesting(false)
  }

  /// Hosting views do not see the system setting.
  static var increasedContrast: Bool? {
    NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? true : nil
  }
}

private struct ScrimLayer: View {
  let model: ScrimModel
  var body: some View {
    CaptureScrim(
      area: model.area, tooSmall: model.tooSmall, edge: model.edge, dimmed: model.dimmed,
      flash: model.flash, increasedContrast: ScrimHost.increasedContrast)
  }
}

private struct PointerLayer: View {
  let model: ScrimModel
  var body: some View {
    if let pointer = model.pointer {
      CapturePointerLabel(
        edge: model.edge, keyLabel: model.keyLabel, pointer: pointer, area: model.area?.size,
        tooSmall: model.tooSmall, increasedContrast: ScrimHost.increasedContrast)
    }
  }
}

/// Takes the pointer for one display's panel and reports it in global top-left points.
private final class PointerView: NSView {
  private weak var overlay: CaptureOverlay?

  init(overlay: CaptureOverlay) {
    self.overlay = overlay
    super.init(frame: .zero)
  }

  required init?(coder: NSCoder) { nil }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas { removeTrackingArea(area) }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
  }

  override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }

  override func mouseMoved(with event: NSEvent) { overlay?.pointerMoved(to: global(event)) }
  override func mouseDragged(with event: NSEvent) { overlay?.pointerMoved(to: global(event)) }
  override func mouseDown(with event: NSEvent) { overlay?.pointerDown(at: global(event)) }
  override func mouseUp(with event: NSEvent) { overlay?.pointerUp(at: global(event)) }

  private func global(_ event: NSEvent) -> CGPoint {
    CaptureOverlay.topLeft(window?.convertPoint(toScreen: event.locationInWindow) ?? .zero)
  }
}

extension NSScreen {
  fileprivate var displayID: CGDirectDisplayID? {
    deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
  }
}
