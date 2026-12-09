import AppKit
import SwiftUI

/// A borderless panel that never activates the lab, so the app the user dictates into stays
/// frontmost. Only the bar panel may become key, to receive S/V/A/W/D/↩/Esc.
final class LabPanel: NSPanel {
  var keyable = false
  override var canBecomeKey: Bool { keyable }
  override var canBecomeMain: Bool { false }

  init(frame: NSRect, keyable: Bool) {
    super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    self.keyable = keyable
    isFloatingPanel = true
    level = .statusBar
    backgroundColor = .clear
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
  }
}

final class FirstMouseHostingView<V: View>: NSHostingView<V> {
  /// When set, clicks outside this rect (flipped view coordinates) fall through the panel.
  var hitRect: (() -> CGRect)?
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? {
    if let hitRect, !hitRect().contains(convert(point, from: superview)) { return nil }
    return super.hitTest(point)
  }
}

/// Bar origin per display, stored as an offset from that display's visibleFrame origin.
enum BarPositions {
  private static let key = "barPositions"

  static func id(of screen: NSScreen) -> String {
    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? "main"
  }

  static func offset(for screen: NSScreen) -> CGPoint? {
    guard let v = (UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]])?[id(of: screen)], v.count == 2
    else { return nil }
    return CGPoint(x: v[0], y: v[1])
  }

  static func set(_ offset: CGPoint?, for screen: NSScreen) {
    var all = (UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]]) ?? [:]
    all[id(of: screen)] = offset.map { [$0.x, $0.y] }
    UserDefaults.standard.set(all, forKey: key)
  }

  static func defaultOrigin(size: CGSize, in visible: CGRect) -> CGPoint {
    CGPoint(x: visible.midX - size.width / 2, y: visible.minY)
  }

  /// Keeps the whole bar inside `visible`: never under the menu bar or notch, never off-screen.
  static func clamp(_ origin: CGPoint, size: CGSize, in visible: CGRect) -> CGPoint {
    CGPoint(
      x: min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - size.width)),
      y: min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - size.height)))
  }
}

struct WindowInfo { let frame: CGRect; let owner: String? }

enum WindowList {
  /// Bounds and owner names need no permission; window titles would.
  static func onScreen() -> [WindowInfo] {
    let own = ProcessInfo.processInfo.processIdentifier
    let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    let list = (raw as? [[String: Any]]) ?? []
    let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
    let windows: [WindowInfo] = list.compactMap { info in
      guard (info[kCGWindowLayer as String] as? Int) == 0,
        ((info[kCGWindowAlpha as String] as? Double) ?? 1) > 0,
        (info[kCGWindowOwnerPID as String] as? Int32) != own,
        let b = info[kCGWindowBounds as String] as? [String: CGFloat],
        let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"], w > 40, h > 40
      else { return nil }
      return WindowInfo(
        frame: CGRect(x: x, y: primaryHeight - y - h, width: w, height: h),
        owner: info[kCGWindowOwnerName as String] as? String)
    }
    if !windows.isEmpty { return windows }
    guard let s = NSScreen.main?.visibleFrame else { return [] }
    return [
      WindowInfo(frame: CGRect(x: s.minX + 80, y: s.midY - 100, width: 520, height: 360), owner: "Fake A"),
      WindowInfo(frame: CGRect(x: s.midX, y: s.midY - 240, width: 600, height: 420), owner: "Fake B"),
    ]
  }
}

/// Dim, highlight and selection for one display. Coordinates are global AppKit points.
final class OverlayView: NSView {
  weak var controller: CaptureController?
  var highlight: CGRect?
  var flash: CGRect?
  var flashAlpha: CGFloat = 0
  private var dragStart: CGPoint?

  override var isFlipped: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
  }

  private func global(_ event: NSEvent) -> CGPoint { NSEvent.mouseLocation }
  private func local(_ r: CGRect) -> CGRect {
    guard let w = window else { return r }
    return r.offsetBy(dx: -w.frame.minX, dy: -w.frame.minY)
  }

  override func mouseMoved(with event: NSEvent) { controller?.hover(at: global(event)) }
  override func mouseDown(with event: NSEvent) {
    controller?.hover(at: global(event))
    dragStart = global(event)
    controller?.pointerDown(at: global(event))
  }
  override func mouseDragged(with event: NSEvent) {
    guard let start = dragStart else { return }
    let p = global(event)
    controller?.dragged(CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y)))
  }
  override func mouseUp(with event: NSEvent) {
    dragStart = nil
    controller?.pointerUp(at: global(event))
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let controller else { return }
    let t = Tokens.current
    let video = controller.settings.mode == .video
    let edge = video ? NSColor.systemRed : NSColor.white
    let hole = highlight.map { local($0).intersection(bounds) }
    let dim = NSBezierPath(rect: bounds)
    if let hole, !hole.isEmpty {
      dim.append(NSBezierPath(rect: hole))
      dim.windingRule = .evenOdd
    }
    NSColor.black.withAlphaComponent(t.dim).setFill()
    dim.fill()
    if let hole, !hole.isEmpty {
      let radius = controller.settings.target == .window ? Tokens.windowRadius : 0
      if controller.settings.target == .window && controller.settings.hoverLook == .tint {
        edge.withAlphaComponent(video ? 0.25 : 0.18).setFill()
        NSBezierPath(roundedRect: hole, xRadius: radius, yRadius: radius).fill()
      } else {
        let outer = hole.insetBy(dx: -t.edgeWidth - t.hairlineWidth / 2, dy: -t.edgeWidth - t.hairlineWidth / 2)
        let hair = NSBezierPath(roundedRect: outer, xRadius: radius, yRadius: radius)
        hair.lineWidth = t.hairlineWidth
        NSColor.black.withAlphaComponent(t.hairlineOpacity).setStroke()
        hair.stroke()
        let line = NSBezierPath(
          roundedRect: hole.insetBy(dx: -t.edgeWidth / 2, dy: -t.edgeWidth / 2), xRadius: radius, yRadius: radius)
        line.lineWidth = t.edgeWidth
        edge.setStroke()
        line.stroke()
      }
    }
    if let flash, flashAlpha > 0 {
      NSColor.white.withAlphaComponent(flashAlpha).setFill()
      local(flash).fill()
    }
  }
}

final class CaptureController {
  let settings: LabSettings
  private var overlays: [LabPanel] = []
  private var bar: LabPanel?
  private var pill: LabPanel?
  private var recording: RecordingModel?
  var demo = false
  var forceHover = false
  private var demoPillAt: CGFloat = 0
  private var keyMonitor: Any?
  private var windows: [WindowInfo] = []
  private var selection: CGRect?
  private var flagsMonitor: Any?
  private var draggingBar = false
  var demoOffset: CGPoint?

  init(settings: LabSettings) { self.settings = settings }

  var isUp: Bool { bar != nil }

  func captureKey() {
    if recording != nil { return stopRecording() }
    if isUp { return dismiss() }
    show()
  }

  // MARK: Showing

  func show() {
    let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
    windows = WindowList.onScreen()
    overlays = demo ? [] : NSScreen.screens.map { screen in
      let panel = LabPanel(frame: screen.frame, keyable: false)
      let view = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
      view.controller = self
      panel.contentView = view
      panel.orderFrontRegardless()
      return panel
    }
    let probe = NSHostingView(rootView: BarView(settings: settings, capture: {}, close: {}, drag: { _ in }, resize: { _ in }))
    probe.appearance = NSAppearance(named: .darkAqua)
    let size = probe.fittingSize
    let host = FirstMouseHostingView(
      rootView: BarView(
        settings: settings, capture: { [weak self] in self?.commit() }, close: { [weak self] in self?.dismiss() },
        drag: { [weak self] in self?.dragBar($0) }, resize: { [weak self] in self?.resizeBar(to: $0) }))
    host.sizingOptions = []
    let bar = LabPanel(frame: NSRect(origin: .zero, size: size), keyable: true)
    bar.appearance = NSAppearance(named: .darkAqua)
    bar.level = .popUpMenu
    bar.contentView = host
    self.bar = bar
    placeBar(bar)
    settings.onSelectionChange = { [weak self] in self?.hover(at: NSEvent.mouseLocation) }
    if demo {
      bar.orderFrontRegardless()
      report("bar", bar)
      let v = pointerScreen().visibleFrame
      print("BAR frame \(NSStringFromRect(bar.frame)) visible \(NSStringFromRect(v)) offset \(demoOffset.map { "\($0)" } ?? "none")")
      fflush(stdout)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
        guard let bar = self?.bar else { return }
        print("BAR settled frame \(NSStringFromRect(bar.frame)) commandHeld \(self?.settings.commandHeld ?? false)")
        fflush(stdout)
      }
    } else {
      bar.makeKeyAndOrderFront(nil)
      installKeys()
    }
    hover(at: NSEvent.mouseLocation)
    let after = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
    settings.note("open: front \(front) → \(after)")
  }

  /// The bar only changes size when a lab setting changes its layout. It then keeps its midpoint
  /// and bottom edge, clamped to the display, instead of growing from the left edge.
  private func resizeBar(to size: CGSize) {
    guard let bar, bar.frame.size != size else { return }
    let v = (bar.screen ?? pointerScreen()).visibleFrame
    let origin = CGPoint(x: bar.frame.midX - size.width / 2, y: bar.frame.minY)
    bar.setFrame(NSRect(origin: BarPositions.clamp(origin, size: size, in: v), size: size), display: true)
  }

  private func pointerScreen() -> NSScreen {
    let p = NSEvent.mouseLocation
    return NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main ?? NSScreen.screens[0]
  }

  private func place(_ panel: NSPanel) {
    let screen = pointerScreen()
    panel.setFrameOrigin(NSPoint(x: screen.frame.midX - panel.frame.width / 2, y: screen.visibleFrame.minY + 24 - 24))
  }

  private func placeBar(_ bar: NSPanel) {
    let screen = pointerScreen()
    let v = screen.visibleFrame
    let stored = demo ? demoOffset : BarPositions.offset(for: screen)
    let origin = stored.map { CGPoint(x: v.minX + $0.x, y: v.minY + $0.y) }
      ?? BarPositions.defaultOrigin(size: bar.frame.size, in: v)
    bar.setFrameOrigin(BarPositions.clamp(origin, size: bar.frame.size, in: v))
  }

  /// Moves the bar with the pointer in a tracking loop on the bar panel, so the panel never activates
  /// the app and the overlays see no events. Double-click resets to bottom centre.
  func dragBar(_ down: NSEvent) {
    guard let bar else { return }
    if down.clickCount == 2 {
      let screen = bar.screen ?? pointerScreen()
      if !demo { BarPositions.set(nil, for: screen) }
      bar.setFrameOrigin(BarPositions.defaultOrigin(size: bar.frame.size, in: screen.visibleFrame))
      return
    }
    let start = NSEvent.mouseLocation
    let startOrigin = bar.frame.origin
    draggingBar = true
    var screen = bar.screen ?? pointerScreen()
    bar.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) {
      event, stop in
      let p = NSEvent.mouseLocation
      screen = NSScreen.screens.first { $0.frame.contains(p) } ?? screen
      let wanted = CGPoint(x: startOrigin.x + p.x - start.x, y: startOrigin.y + p.y - start.y)
      bar.setFrameOrigin(BarPositions.clamp(wanted, size: bar.frame.size, in: screen.visibleFrame))
      if event?.type == .leftMouseUp { stop.pointee = true }
    }
    draggingBar = false
    let v = screen.visibleFrame
    if !demo { BarPositions.set(CGPoint(x: bar.frame.minX - v.minX, y: bar.frame.minY - v.minY), for: screen) }
    hover(at: NSEvent.mouseLocation)
  }

  private func report(_ name: String, _ panel: NSPanel) {
    print("WINDOW \(name) \(panel.windowNumber)")
    fflush(stdout)
  }

  private func installKeys() {
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, self.isUp, event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
        return event
      }
      switch event.keyCode {
      case 36, 76: self.commit()
      case 53: self.dismiss()
      default:
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "s": self.settings.mode = .screenshot
        case "v": self.settings.mode = .video
        case "a": self.settings.target = .area
        case "w": self.settings.target = .window
        case "d": self.settings.target = .display
        default: return event
        }
      }
      return nil
    }
    flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
      self?.settings.commandHeld = event.modifierFlags.contains(.command)
      return event
    }
  }

  // MARK: Pointer

  /// Re-reads the window list on every call: a list taken when the bar opened goes stale as soon as
  /// a window moves or closes, and the highlight must match what is under the pointer now.
  func hover(at p: CGPoint) {
    guard bar != nil, !draggingBar else { return }
    switch settings.target {
    case .area: selection = nil
    case .window:
      windows = WindowList.onScreen()
      selection = windows.first { $0.frame.contains(p) }?.frame
    case .display: selection = pointerScreen().frame
    }
    redraw()
  }

  func pointerDown(at p: CGPoint) {
    if settings.target == .area { selection = nil; redraw() }
  }

  func dragged(_ rect: CGRect) {
    guard settings.target == .area else { return }
    selection = rect
    redraw()
  }

  func pointerUp(at p: CGPoint) {
    if settings.target == .area, let s = selection, s.width < 4 || s.height < 4 { selection = nil }
    if settings.target != .area { hover(at: p) }
    if selection != nil { commit() }
  }

  private func redraw() {
    for panel in overlays {
      guard let view = panel.contentView as? OverlayView else { continue }
      view.highlight = selection
      view.needsDisplay = true
    }
  }

  // MARK: Capture

  private func commit() {
    if selection == nil, settings.target == .display { selection = pointerScreen().frame }
    guard let rect = selection else { return settings.note("nothing selected") }
    if settings.mode == .video { return startRecording(rect) }
    flash(rect)
    settings.note("✓ Added \(Int(rect.width))×\(Int(rect.height)) pt (fake)")
    if settings.afterCapture == .close {
      DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.flashFade) { self.dismiss() }
    }
    showChip()
  }

  private func flash(_ rect: CGRect) {
    let peak = Tokens.current.flashPeak
    let views = overlays.compactMap { $0.contentView as? OverlayView }
    let steps = Tokens.reduceMotion ? 1 : 7
    let total = Tokens.reduceMotion ? Tokens.flashHoldReduced : Tokens.flashFade
    for v in views { v.flash = rect; v.flashAlpha = peak; v.needsDisplay = true }
    for i in 1...steps {
      DispatchQueue.main.asyncAfter(deadline: .now() + total * Double(i) / Double(steps)) {
        for v in views {
          v.flashAlpha = i == steps ? 0 : peak * (1 - Double(i) / Double(steps))
          v.needsDisplay = true
        }
      }
    }
  }

  private func showChip() {
    let host = NSHostingView(rootView: ChipView())
    let chip = LabPanel(frame: NSRect(origin: .zero, size: host.fittingSize), keyable: false)
    chip.level = .popUpMenu
    chip.ignoresMouseEvents = true
    chip.contentView = host
    place(chip)
    if let bar, settings.afterCapture == .stayOpen {
      chip.setFrameOrigin(NSPoint(x: bar.frame.midX - chip.frame.width / 2, y: bar.frame.maxY))
    }
    chip.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.confirm) { self.fadeOut([chip]) }
  }

  func startRecording(_ rect: CGRect) {
    let model = RecordingModel(started: .now, forceHover: forceHover)
    recording = model
    settings.note("recording \(Int(rect.width))×\(Int(rect.height)) pt (fake)")
    dismiss(animated: false)
    let stop: () -> Void = { [weak self] in self?.stopRecording() }
    let discard: () -> Void = { [weak self] in self?.discardRecording() }
    let screen = pointerScreen()
    let frame: NSRect
    let root: AnyView
    switch settings.stopPlacement {
    case .notch:
      let top = screen.safeAreaInsets.top
      if top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
        let notchWidth = screen.frame.width - l.width - r.width
        let x = screen.frame.minX + l.width - NotchStopView.leftWing
        frame = NSRect(x: x, y: screen.frame.maxY - top, width: NotchStopView.leftWing + notchWidth + 340, height: top)
        root = AnyView(NotchStopView(model: model, notchWidth: notchWidth, height: top, stop: stop, discard: discard))
      } else {
        let h: CGFloat = 32
        frame = NSRect(x: screen.frame.midX - 220, y: screen.frame.maxY - h, width: 440, height: h)
        root = AnyView(NotchStopView(model: model, notchWidth: nil, height: h, stop: stop, discard: discard))
      }
    case .bar:
      frame = NSRect(x: screen.frame.midX - 240, y: screen.visibleFrame.minY + 120 - 24, width: 480, height: 88)
      root = AnyView(BarStopView(model: model, stop: stop, discard: discard))
    }
    let pill = LabPanel(frame: frame, keyable: false)
    pill.level = .popUpMenu
    if !demo { pill.sharingType = .none }
    let pillHost = FirstMouseHostingView(rootView: root)
    if settings.stopPlacement == .notch { pillHost.hitRect = { [weak model] in model?.visibleRect ?? .zero } }
    pill.contentView = pillHost
    pill.orderFrontRegardless()
    self.pill = pill
    if demo {
      report("pill", pill)
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
        print("PILL frame \(NSStringFromRect(pill.frame)) visible \(NSStringFromRect(model.visibleRect))")
        fflush(stdout)
      }
    }
  }

  private func stopRecording() {
    guard let model = recording else { return }
    recording = nil
    settings.note("✓ Added video \(Int(Date.now.timeIntervalSince(model.started))) s (fake)")
    if let pill { fadeOut([pill]) }
    pill = nil
    showChip()
  }

  private func discardRecording() {
    recording = nil
    settings.note("recording discarded")
    if let pill { fadeOut([pill]) }
    pill = nil
  }

  // MARK: Closing

  func dismiss(animated: Bool = true) {
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
    keyMonitor = nil
    flagsMonitor = nil
    settings.onSelectionChange = nil
    settings.commandHeld = false
    let panels = overlays + [bar].compactMap { $0 }
    overlays = []
    bar = nil
    selection = nil
    if animated { fadeOut(panels) } else { panels.forEach { $0.orderOut(nil) } }
  }

  private func fadeOut(_ panels: [NSPanel]) {
    guard !Tokens.reduceMotion else { return panels.forEach { $0.orderOut(nil) } }
    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = Tokens.exitFade
      panels.forEach { $0.animator().alphaValue = 0 }
    } completionHandler: {
      MainActor.assumeIsolated { panels.forEach { $0.orderOut(nil) } }
    }
  }
}
