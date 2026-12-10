#if FEATURE_CAPTURE
  import AppKit
  import DesignSystem
  import DictationCore
  import OverlayCore
  import SwiftUI
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "capture")

  /// The capture bar's overlay: one dimming panel per display that rings what the bar's target
  /// takes under the pointer: a dragged area, the window or the display. The panels never become key, so the focused app and
  /// the dictation keep the keyboard, and Esc still reaches the cancel shortcut. They are left
  /// out of screen sharing so no capture ever contains them.
  @MainActor public final class CaptureOverlay {
    /// Each pick in the overlay.
    public var onSelect: (CaptureSelection) -> Void = { _ in }
    /// Called when a shown overlay goes away.
    public var onDismiss: () -> Void = {}
    public private(set) var mode = CaptureMode.screenshot
    public private(set) var target = CaptureTarget.area

    /// What the panels show. The one record of whether the overlay is up.
    private enum OverlayState {
      case hidden
      case picking(CaptureMode)
      /// A video records with the overlay down: only its red edge, the pointer passing through.
      case holdingEdge(CaptureHighlight)
    }

    private var state = OverlayState.hidden
    private var isPicking: Bool { if case .picking = state { true } else { false } }
    private var panels: [CGDirectDisplayID: (panel: NSPanel, model: ScrimModel)] = [:]
    private var targeting = CaptureTargeting(windows: [], displays: [])
    private var press: CGPoint?
    /// One pick per show: a second click while the first flashes is ignored.
    private var hasPicked = false
    private var windowLoad: Task<Void, Never>?
    private var screenWatch: Task<Void, Never>?
    private var confirmReset: Task<Void, Never>?
    /// Picks since the overlay was shown, for the `✓ 2 added` chip.
    private var picks = 0
    /// The region of the last pick, in global top-left points.
    private var picked: CaptureHighlight?
    /// The region a video records, in global top-left points: it keeps a red edge there, shown
    /// or hidden.
    private var recording: CaptureHighlight?
    /// The pointer's last position, to redraw the target when the confirm chip reverts.
    private var last: CGPoint?

    public init() {}

    /// The window numbers of the panels on screen, for a capture filter to leave out.
    public var windowNumbers: [Int] { panels.values.map { $0.panel.windowNumber } }

    /// The displays a panel covers now.
    public var shownDisplays: [CGDirectDisplayID] { panels.keys.sorted() }

    public var isShown: Bool { isPicking }

    /// Shows the overlay armed for `mode` and `target`, or rearms it when it is already up.
    public func show(mode: CaptureMode, target: CaptureTarget) {
      if !isPicking {
        teardown()
        present()
      }
      hasPicked = false
      state = .picking(mode)
      self.mode = mode
      self.target = target
      press = nil
      for entry in panels.values { entry.model.edge = mode == .video ? .video : .screenshot }
      pointerMoved(to: Self.pointer())
      logger.notice("Capture overlay \(mode.rawValue, privacy: .public) \(target.rawValue, privacy: .public)")
    }

    /// Return on the bar: takes the window or display under the pointer. An area needs a drag.
    public func confirm() {
      guard isPicking, let point = last ?? Optional(Self.pointer()),
        let selection = targeting.selection(at: point, mode: mode, target: target)
      else { return }
      pick(selection)
    }

    /// Hides the overlay and drops a pending pointer press. Safe to call when it is already hidden.
    /// While a video records, the panels stay with only its red edge.
    public func dismiss() {
      if isPicking {
        onDismiss()
        NSCursor.arrow.set()
      }
      press = nil
      teardown()
      if let recording { showRecording(recording) }
    }

    /// Hides the overlay after a Video pick and keeps a red edge round the recorded region,
    /// with no dim and the pointer passing through, until `endRecording()`.
    public func holdRecording() {
      recording = picked
      dismiss()
    }

    public func endRecording() {
      recording = nil
      for entry in panels.values { entry.model.recording = nil }
      if case .holdingEdge = state { teardown() }
    }

    /// Returns once the window list an area or window pick names its source from has loaded.
    public func windowsLoaded() async {
      await windowLoad?.value
    }

    private func teardown() {
      windowLoad?.cancel()
      screenWatch?.cancel()
      confirmReset?.cancel()
      for entry in panels.values { entry.panel.orderOut(nil) }
      panels = [:]
      state = .hidden
    }

    private func showRecording(_ region: CaptureHighlight) {
      present(loadingWindows: false)
      state = .holdingEdge(region)
      for (id, entry) in panels {
        entry.panel.ignoresMouseEvents = true
        entry.model.dimmed = false
        entry.model.edge = .video
        entry.model.recording = nil
        entry.model.highlight = region.local(on: id)
      }
    }

    public func pointerMoved(to point: CGPoint) {
      guard isPicking else { return }
      let highlight = highlight(at: point)
      for (id, entry) in panels {
        entry.model.highlight = highlight.map {
          var local = $0.local(on: id)
          local.chip = entry.model.confirm ?? $0.chip
          return local
        }
      }
      NSCursor.crosshair.set()
      last = point
    }

    /// What the target rings under the pointer: the drag in progress, the window or the display.
    private func highlight(at point: CGPoint) -> CaptureHighlight? {
      switch target {
      case .area:
        guard let press else { return nil }
        let area = CaptureTargeting.area(from: press, to: point)
        let small = CaptureTargeting.isTooSmall(from: press, to: point)
        return CaptureHighlight(
          rect: area, kind: .area, chip: CaptureChipText.area(area.size, tooSmall: small), tooSmall: small,
          anchor: point)
      case .window:
        return targeting.window(at: point).map {
          CaptureHighlight(
            rect: $0.frame, kind: .window, chip: CaptureChipText.window($0.frame.size, app: $0.app))
        }
      case .display:
        return targeting.display(at: point).map {
          CaptureHighlight(rect: $0.frame, kind: .display, chip: CaptureChipText.display($0.frame.size))
        }
      }
    }

    public func pointerDown(at point: CGPoint) {
      guard isPicking else { return }
      press = point
    }

    public func pointerUp(at point: CGPoint) {
      guard let start = press, isPicking else { return }
      press = nil
      if let selection = targeting.selection(from: start, to: point, mode: mode, target: target) {
        pick(selection)
      }
      pointerMoved(to: point)
    }

    private func pick(_ selection: CaptureSelection) {
      guard !hasPicked else { return }
      hasPicked = true
      var selection = selection
      selection.source = selection.target.sourceName(
        windows: targeting.windows, displayName: NSScreen.localizedName(for:))
      logger.debug("Capture source: \(selection.source ?? "none", privacy: .private)")
      logger.notice("Capture picked: \(Self.logName(of: selection), privacy: .public)")
      picked = targeting.frame(of: selection).map {
        CaptureHighlight(rect: $0, kind: Self.highlightKind(of: selection))
      }
      flash(picked)
      if selection.mode == .screenshot { confirmAdded() }
      onSelect(selection)
    }

    private func present(loadingWindows: Bool = true) {
      var displays: [(id: CGDirectDisplayID, frame: CGRect)] = []
      for screen in NSScreen.screens {
        guard let id = screen.displayID else { continue }
        let panel = NonActivatingPanel.overlay(size: screen.frame.size)
        panel.level = .statusBar
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        let model = ScrimModel()
        model.insets = EdgeInsets(
          top: screen.frame.maxY - screen.visibleFrame.maxY, leading: 0,
          bottom: screen.visibleFrame.minY - screen.frame.minY, trailing: 0)
        model.recording = recording?.local(on: id)
        let bounds = CGDisplayBounds(id)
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
        displays.append((id, bounds))
      }
      targeting = CaptureTargeting(windows: [], displays: displays)
      picks = 0
      screenWatch = Task {
        for await _ in NotificationCenter.default.notifications(
          named: NSApplication.didChangeScreenParametersNotification)
        {
          rebuild()
        }
      }
      guard loadingWindows else { return }
      let pid = ProcessInfo.processInfo.processIdentifier
      windowLoad = Task {
        let windows = await Self.windows(excluding: pid)
        guard !Task.isCancelled else { return }
        targeting.windows = windows
        pointerMoved(to: Self.pointer())
      }
    }

    /// A display came or went: the panels follow the new layout and keep the mode.
    private func rebuild() {
      let wasPicking = isPicking
      teardown()
      if wasPicking {
        present()
        state = .picking(mode)
      } else if let recording {
        showRecording(recording)
      }
    }

    /// The target's chip reads `✓ Added` for `confirmDuration`, then reverts.
    private func confirmAdded() {
      picks += 1
      let text = CaptureChipText.added(picks)
      for entry in panels.values { entry.model.confirm = text }
      confirmReset?.cancel()
      confirmReset = Task {
        try? await Task.sleep(for: CaptureStyle.confirmDuration)
        guard !Task.isCancelled else { return }
        for entry in panels.values { entry.model.confirm = nil }
        if let last { pointerMoved(to: last) }
      }
    }

    /// Confirms a pick at once, before the screenshot is taken. The panels are left out of
    /// every capture, so the flash never shows in one.
    private func flash(_ region: CaptureHighlight?) {
      for (id, entry) in panels {
        entry.model.flash = region?.local(on: id)
        entry.model.flashes += 1
      }
    }

    private static func pointer() -> CGPoint {
      topLeft(NSEvent.mouseLocation)
    }

    /// AppKit's bottom-left screen point in global top-left points, as CoreGraphics uses.
    fileprivate static func topLeft(_ point: CGPoint) -> CGPoint {
      CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
    }

    private static func highlightKind(of selection: CaptureSelection) -> CaptureHighlight.Kind {
      switch selection.target {
      case .window: .window
      case .display: .display
      case .area: .area
      }
    }

    private static func logName(of selection: CaptureSelection) -> String {
      switch selection.target {
      case .window: "window"
      case .display: "display"
      case .area: "area"
      }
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
          let number = info[kCGWindowNumber as String] as? CGWindowID,
          let bounds = info[kCGWindowBounds as String] as? NSDictionary,
          let frame = CGRect(dictionaryRepresentation: bounds)
        else { return nil }
        return CaptureWindow(id: number, frame: frame, app: info[kCGWindowOwnerName as String] as? String)
      }
    }
  }

  @MainActor @Observable private final class ScrimModel {
    var highlight: CaptureHighlight?
    var edge = CaptureStyle.Edge.screenshot
    var dimmed = true
    var insets = EdgeInsets()
    var confirm: String?
    var recording: CaptureHighlight?
    var flash: CaptureHighlight?
    var flashes = 0
  }

  private struct ScrimHost: View {
    let model: ScrimModel
    var body: some View {
      CaptureScrim(
        highlight: model.highlight, edge: model.edge, dimmed: model.dimmed,
        insets: model.insets, recording: model.recording, flash: model.flash, flashes: model.flashes,
        increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? true : nil)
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

  extension CaptureHighlight {
    /// From global top-left points to the points of the display's panel.
    fileprivate func local(on id: CGDirectDisplayID) -> CaptureHighlight {
      let origin = CGDisplayBounds(id).origin
      var local = self
      local.rect = rect.offsetBy(dx: -origin.x, dy: -origin.y)
      local.anchor = anchor.map { CGPoint(x: $0.x - origin.x, y: $0.y - origin.y) }
      return local
    }
  }

  extension NSScreen {
    var displayID: CGDirectDisplayID? {
      deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// The name a capture of display `id` is saved under.
    public static func localizedName(for id: CGDirectDisplayID) -> String? {
      screens.first { $0.displayID == id }?.localizedName
    }
  }
#endif
