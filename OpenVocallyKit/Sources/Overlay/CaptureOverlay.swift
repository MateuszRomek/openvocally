#if FEATURE_CAPTURE
  import AppKit
  import DesignSystem
  import DictationCore
  import OverlayCore
  import SwiftUI
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "capture")
  private let signposter = OSSignposter(subsystem: "com.openvocally.app", category: "latency")

  /// The Capture key's overlay: one dimming panel per display that rings the window under the
  /// pointer and takes a click or a drag. The panels never become key, so the focused app and
  /// the dictation keep the keyboard, and Esc still reaches the cancel shortcut. They are left
  /// out of screen sharing so no capture ever contains them.
  @MainActor public final class CaptureOverlay {
    public private(set) var step = CaptureStep.hidden
    /// Each pick in the overlay. The overlay stays up after a pick so one dictation can take
    /// several screenshots.
    public var onSelect: (CaptureSelection) -> Void = { _ in }
    /// Called when a shown overlay goes away.
    public var onDismiss: () -> Void = {}
    /// Off only for a Debug probe that screenshots the overlay itself.
    public var excludedFromCapture = true
    /// Off once the dictation has its one video, so the key steps Screenshot and hidden only.
    public var offersVideo = true
    /// The Capture key's label, such as "⌥S", for the mode chip; nil when none is bound.
    public var keyHint: String?

    private var panels: [CGDirectDisplayID: (panel: NSPanel, model: ScrimModel)] = [:]
    private var targeting = CaptureTargeting(windows: [], displays: [])
    private var press: CGPoint?
    private var windowLoad: Task<Void, Never>?
    private var screenWatch: Task<Void, Never>?
    private var confirmReset: Task<Void, Never>?
    /// Picks since the overlay was shown, for the `✓ 2 added` chip.
    private var picks = 0
    /// The region of the last pick, in global top-left points, and what it is.
    private var picked: (rect: CGRect, kind: CaptureHighlight.Kind)?
    /// The region a video records: it keeps a red edge there, shown or hidden.
    private var recording: (rect: CGRect, kind: CaptureHighlight.Kind)?
    /// The pointer's last position, to redraw the target when the confirm chip reverts.
    private var last: CGPoint?

    public init() {}

    /// The window numbers of the panels on screen, for a capture filter to leave out.
    public var windowNumbers: [Int] { panels.values.map { $0.panel.windowNumber } }

    /// The displays a panel covers now.
    public var shownDisplays: [CGDirectDisplayID] { panels.keys.sorted() }

    /// One Capture key press. `pressedAt` is when the key went down, for the CAP-01 mark.
    public func advance(pressedAt: HostTime) {
      step = step.next(offeringVideo: offersVideo)
      switch step {
      case .hidden:
        dismiss()
      case .shown(let mode):
        if panels.isEmpty || panels.values.contains(where: { $0.panel.ignoresMouseEvents }) {
          teardown()
          present()
        }
        for entry in panels.values { entry.model.edge = mode == .video ? .video : .screenshot }
        pointerMoved(to: Self.pointer(primaryHeight: NSScreen.screens.first?.frame.maxY ?? 0))
        let ms = HostTime.now().milliseconds(since: pressedAt)
        signposter.emitEvent("CAP-01", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
        logger.notice("Capture overlay \(String(describing: mode), privacy: .public)")
      }
    }

    /// Hides the overlay and resets the cycle. Safe to call when it is already hidden.
    /// While a video records, the panels stay with only its red edge.
    public func dismiss() {
      let shown = !panels.isEmpty && !panels.values.contains { $0.panel.ignoresMouseEvents }
      if shown {
        onDismiss()
        NSCursor.arrow.set()
      }
      step = .hidden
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
      if step == .hidden { teardown() }
    }

    private func teardown() {
      windowLoad?.cancel()
      screenWatch?.cancel()
      confirmReset?.cancel()
      for entry in panels.values { entry.panel.orderOut(nil) }
      panels = [:]
    }

    private func showRecording(_ rect: (rect: CGRect, kind: CaptureHighlight.Kind)) {
      present(loadingWindows: false)
      for (id, entry) in panels {
        entry.panel.ignoresMouseEvents = true
        entry.model.dimmed = false
        entry.model.edge = .video
        entry.model.modeChip = nil
        entry.model.recording = nil
        entry.model.highlight = local(rect, on: id)
      }
    }

    private func local(_ region: (rect: CGRect, kind: CaptureHighlight.Kind), on id: CGDirectDisplayID)
      -> CaptureHighlight
    {
      let bounds = CGDisplayBounds(id)
      return CaptureHighlight(
        rect: region.rect.offsetBy(dx: -bounds.minX, dy: -bounds.minY), kind: region.kind)
    }

    public func pointerMoved(to point: CGPoint) {
      guard case .shown(let mode) = step else { return }
      let display = targeting.display(at: point)
      var target: (rect: CGRect, kind: CaptureHighlight.Kind, chip: String, tooSmall: Bool, anchor: CGPoint?)?
      if let press {
        let area = CaptureTargeting.area(from: press, to: point)
        let small = CaptureTargeting.isTooSmall(from: press, to: point)
        target = (area, .area, CaptureChipText.area(area.size, tooSmall: small), small, point)
      } else if let window = targeting.window(at: point) {
        target = (
          window.frame, .window, CaptureChipText.window(window.frame.size, app: window.app), false, nil
        )
      } else if let display {
        target = (display.frame, .display, CaptureChipText.display(display.frame.size), false, nil)
      }
      let next: String? = mode == .screenshot ? (offersVideo ? "Video" : "Off") : "Off"
      for (id, entry) in panels {
        let bounds = CGDisplayBounds(id)
        entry.model.highlight = target.map {
          CaptureHighlight(
            rect: $0.rect.offsetBy(dx: -bounds.minX, dy: -bounds.minY), kind: $0.kind,
            chip: entry.model.confirm ?? $0.chip, tooSmall: $0.tooSmall,
            anchor: $0.anchor.map { CGPoint(x: $0.x - bounds.minX, y: $0.y - bounds.minY) })
        }
        entry.model.modeChip =
          display?.id == id
          ? CaptureModeChip(edge: mode == .video ? .video : .screenshot, next: next, key: keyHint) : nil
      }
      NSCursor.crosshair.set()
      last = point
    }

    public func pointerDown(at point: CGPoint) {
      press = point
    }

    public func pointerUp(at point: CGPoint) {
      guard let start = press, case .shown(let mode) = step else { return }
      press = nil
      if let selection = targeting.selection(from: start, to: point, mode: mode) {
        logger.notice("Capture picked: \(Self.logName(of: selection), privacy: .public)")
        picked = targeting.frame(of: selection).map { ($0, Self.highlightKind(of: selection)) }
        flash(picked)
        if mode == .screenshot { confirm() }
        onSelect(selection)
      }
      pointerMoved(to: point)
    }

    private func present(loadingWindows: Bool = true) {
      let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
      var displays: [(id: CGDirectDisplayID, frame: CGRect)] = []
      for screen in NSScreen.screens {
        guard let id = screen.displayID else { continue }
        let panel = NonActivatingPanel.overlay(size: screen.frame.size)
        panel.level = .statusBar
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.sharingType = excludedFromCapture ? .none : .readOnly
        let model = ScrimModel()
        model.insets = EdgeInsets(
          top: screen.frame.maxY - screen.visibleFrame.maxY, leading: 0,
          bottom: screen.visibleFrame.minY - screen.frame.minY, trailing: 0)
        model.recording = recording.map { local($0, on: id) }
        let bounds = CGDisplayBounds(id)
        let view = PointerView(origin: bounds.origin, primaryHeight: primaryHeight, overlay: self)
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
        pointerMoved(to: Self.pointer(primaryHeight: primaryHeight))
      }
    }

    /// A display came or went: the panels follow the new layout and keep the mode.
    private func rebuild() {
      teardown()
      if case .shown = step {
        present()
      } else if let recording {
        showRecording(recording)
      }
    }

    /// The target's chip reads `✓ Added` for `confirmDuration`, then reverts.
    private func confirm() {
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
    private func flash(_ region: (rect: CGRect, kind: CaptureHighlight.Kind)?) {
      for (id, entry) in panels {
        entry.model.flash = region.map { local($0, on: id) }
        entry.model.flashes += 1
      }
    }

    private static func pointer(primaryHeight: CGFloat) -> CGPoint {
      let location = NSEvent.mouseLocation
      return CGPoint(x: location.x, y: primaryHeight - location.y)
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
    var modeChip: CaptureModeChip?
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
        highlight: model.highlight, edge: model.edge, dimmed: model.dimmed, modeChip: model.modeChip,
        insets: model.insets, recording: model.recording, flash: model.flash, flashes: model.flashes,
        increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? true : nil)
    }
  }

  /// Takes the pointer for one display's panel and reports it in global top-left points.
  private final class PointerView: NSView {
    private let origin: CGPoint
    private let primaryHeight: CGFloat
    private weak var overlay: CaptureOverlay?

    init(origin: CGPoint, primaryHeight: CGFloat, overlay: CaptureOverlay) {
      self.origin = origin
      self.primaryHeight = primaryHeight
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
      let screen = window?.convertPoint(toScreen: event.locationInWindow) ?? .zero
      return CGPoint(x: screen.x, y: primaryHeight - screen.y)
    }
  }

  extension NSScreen {
    fileprivate var displayID: CGDirectDisplayID? {
      deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
  }
#endif
