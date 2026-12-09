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
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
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

struct BarView: View {
  @Bindable var settings: LabSettings
  let capture: () -> Void
  let close: () -> Void
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    let iconsOnly = settings.barStyle == .iconsKeys
    HStack(spacing: 10) {
      segment(Mode.allCases, selection: $settings.mode, iconsOnly: iconsOnly) {
        switch $0 {
        case .screenshot: ("Screenshot", "camera", "S")
        case .video: ("Video", "video", "V")
        }
      }
      Divider().frame(height: 20)
      segment(Target.allCases, selection: $settings.target, iconsOnly: iconsOnly) {
        switch $0 {
        case .area: ("Area", "rectangle.dashed", "A")
        case .window: ("Window", "macwindow", "W")
        case .display: ("Display", "display", "D")
        }
      }
      Divider().frame(height: 20)
      Button(action: capture) {
        Label(settings.mode == .video ? "Record ↩" : "Capture ↩", systemImage: settings.mode == .video ? "record.circle" : "camera.aperture")
      }
      .buttonStyle(.borderedProminent)
      .tint(settings.mode == .video ? .red : .accentColor)
      Button(action: close) { Image(systemName: "xmark") }
        .buttonStyle(.borderless)
        .help("Close (Esc)")
    }
    .controlSize(.regular)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(.regularMaterial, in: Capsule())
    .overlay(Capsule().strokeBorder(.primary.opacity(contrast == .increased ? 0.6 : 0.12), lineWidth: 1))
    .fixedSize()
    .padding(12)
  }

  private func segment<T: Hashable>(
    _ cases: [T], selection: Binding<T>, iconsOnly: Bool, info: @escaping (T) -> (String, String, String)
  ) -> some View {
    Picker("", selection: selection) {
      ForEach(cases, id: \.self) { c in
        let (title, icon, key) = info(c)
        if iconsOnly {
          Label("\(key)", systemImage: icon).labelStyle(.titleAndIcon).help(title)
        } else {
          Label(title, systemImage: icon).help("\(title) (\(key))")
        }
      }
    }
    .pickerStyle(.segmented)
    .labelsHidden()
    .fixedSize()
  }
}

struct PillView: View {
  let started: Date
  let stop: () -> Void
  var body: some View {
    Button(action: stop) {
      HStack(spacing: 6) {
        Circle().fill(.red).frame(width: 8, height: 8)
        TimelineView(.periodic(from: started, by: 1)) { ctx in
          let s = Int(ctx.date.timeIntervalSince(started))
          Text(String(format: "%d:%02d", s / 60, s % 60)).monospacedDigit()
        }
      }
      .padding(.horizontal, 12).padding(.vertical, 6)
      .background(.black.opacity(0.85), in: Capsule())
      .foregroundStyle(.white)
    }
    .buttonStyle(.plain)
    .padding(8)
  }
}

struct ChipView: View {
  var body: some View {
    Text("✓ Added").font(.callout.weight(.medium)).foregroundStyle(.white)
      .padding(.horizontal, 12).padding(.vertical, 6)
      .background(.black.opacity(0.85), in: Capsule())
      .padding(8)
  }
}

final class CaptureController {
  let settings: LabSettings
  private var overlays: [LabPanel] = []
  private var bar: LabPanel?
  private var pill: LabPanel?
  private var keyMonitor: Any?
  private var windows: [WindowInfo] = []
  private var selection: CGRect?
  private var recordingSince: Date?

  init(settings: LabSettings) { self.settings = settings }

  var isUp: Bool { bar != nil }

  func captureKey() {
    if recordingSince != nil { return stopRecording() }
    if isUp { return dismiss() }
    show()
  }

  // MARK: Showing

  private func show() {
    let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
    windows = WindowList.onScreen()
    overlays = NSScreen.screens.map { screen in
      let panel = LabPanel(frame: screen.frame, keyable: false)
      let view = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
      view.controller = self
      panel.contentView = view
      panel.orderFrontRegardless()
      return panel
    }
    let host = FirstMouseHostingView(
      rootView: BarView(settings: settings, capture: { [weak self] in self?.commit() }, close: { [weak self] in self?.dismiss() }))
    let bar = LabPanel(frame: NSRect(origin: .zero, size: host.fittingSize), keyable: true)
    bar.level = .popUpMenu
    bar.contentView = host
    self.bar = bar
    place(bar)
    bar.makeKeyAndOrderFront(nil)
    installKeys()
    hover(at: NSEvent.mouseLocation)
    let after = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
    settings.note("open: front \(front) → \(after)")
  }

  private func pointerScreen() -> NSScreen {
    let p = NSEvent.mouseLocation
    return NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main ?? NSScreen.screens[0]
  }

  private func place(_ panel: NSPanel) {
    let screen = pointerScreen()
    let size = panel.frame.size
    let x = screen.frame.midX - size.width / 2
    let y: CGFloat
    switch settings.position {
    case .bottomCentre: y = screen.visibleFrame.minY + 24
    case .underNotch:
      let notch = max(screen.safeAreaInsets.top, NSStatusBar.system.thickness)
      // 44 pt clears the dictation pill hanging under the notch.
      y = screen.frame.maxY - notch - 44 - size.height
    }
    panel.setFrameOrigin(NSPoint(x: x, y: y))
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
        self.hover(at: NSEvent.mouseLocation)
      }
      return nil
    }
  }

  // MARK: Pointer

  func hover(at p: CGPoint) {
    switch settings.target {
    case .area: selection = nil
    case .window: selection = windows.first { $0.frame.contains(p) }?.frame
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

  private func startRecording(_ rect: CGRect) {
    recordingSince = .now
    settings.note("recording \(Int(rect.width))×\(Int(rect.height)) pt (fake)")
    dismiss(animated: false)
    let host = FirstMouseHostingView(rootView: PillView(started: .now) { [weak self] in self?.stopRecording() })
    let pill = LabPanel(frame: NSRect(origin: .zero, size: host.fittingSize), keyable: false)
    pill.level = .popUpMenu
    pill.contentView = host
    place(pill)
    pill.orderFrontRegardless()
    self.pill = pill
  }

  private func stopRecording() {
    guard let since = recordingSince else { return }
    recordingSince = nil
    settings.note("✓ Added video \(Int(Date.now.timeIntervalSince(since))) s (fake)")
    if let pill { fadeOut([pill]) }
    pill = nil
    showChip()
  }

  // MARK: Closing

  func dismiss(animated: Bool = true) {
    if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    keyMonitor = nil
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
