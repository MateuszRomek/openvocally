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

    private var panels: [CGDirectDisplayID: (panel: NSPanel, model: ScrimModel)] = [:]
    private var targeting = CaptureTargeting(windows: [], displays: [])
    private var press: CGPoint?
    private var windowLoad: Task<Void, Never>?
    private var screenWatch: Task<Void, Never>?

    public init() {}

    /// The window numbers of the panels on screen, for a capture filter to leave out.
    public var windowNumbers: [Int] { panels.values.map { $0.panel.windowNumber } }

    /// The displays a panel covers now.
    public var shownDisplays: [CGDirectDisplayID] { panels.keys.sorted() }

    /// One Capture key press. `pressedAt` is when the key went down, for the CAP-01 mark.
    public func advance(pressedAt: HostTime) {
      step = step.next
      switch step {
      case .hidden:
        dismiss()
      case .shown(let mode):
        let first = panels.isEmpty
        if first { present() }
        let ms = HostTime.now().milliseconds(since: pressedAt)
        signposter.emitEvent("CAP-01", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
        logger.notice("Capture overlay \(String(describing: mode), privacy: .public)")
      }
    }

    /// Hides the overlay and resets the cycle. Safe to call when it is already hidden.
    public func dismiss() {
      if !panels.isEmpty { onDismiss() }
      step = .hidden
      press = nil
      windowLoad?.cancel()
      screenWatch?.cancel()
      for entry in panels.values { entry.panel.orderOut(nil) }
      panels = [:]
    }

    public func pointerMoved(to point: CGPoint) {
      if let press {
        highlight(CaptureTargeting.area(from: press, to: point))
      } else {
        highlight(targeting.window(at: point)?.frame)
      }
    }

    public func pointerDown(at point: CGPoint) {
      press = point
    }

    public func pointerUp(at point: CGPoint) {
      guard let start = press, case .shown(let mode) = step else { return }
      press = nil
      if let selection = targeting.selection(from: start, to: point, mode: mode) {
        logger.notice("Capture picked: \(Self.kind(of: selection), privacy: .public)")
        onSelect(selection)
      }
      pointerMoved(to: point)
    }

    /// Shows a taken screenshot in place, above the dim, so what is drawn on it stays put while
    /// the screen underneath changes. `frame` is in global top-left points. The next pick
    /// replaces it.
    public func freeze(_ image: CGImage, in frame: CGRect) {
      for (id, entry) in panels {
        let bounds = CGDisplayBounds(id)
        entry.model.frozen =
          frame.intersects(bounds)
          ? FrozenShot(image: image, frame: frame.offsetBy(dx: -bounds.minX, dy: -bounds.minY)) : nil
      }
    }

    private func present() {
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
      let pid = ProcessInfo.processInfo.processIdentifier
      windowLoad = Task {
        let windows = await Self.windows(excluding: pid)
        guard !Task.isCancelled else { return }
        targeting.windows = windows
        pointerMoved(to: Self.pointer(primaryHeight: primaryHeight))
      }
      screenWatch = Task {
        for await _ in NotificationCenter.default.notifications(
          named: NSApplication.didChangeScreenParametersNotification)
        {
          rebuild()
        }
      }
    }

    /// A display came or went: the panels follow the new layout and keep the mode.
    private func rebuild() {
      let kept = step
      dismiss()
      guard case .shown = kept else { return }
      step = kept
      present()
    }

    private func highlight(_ rect: CGRect?) {
      for (id, entry) in panels {
        let bounds = CGDisplayBounds(id)
        entry.model.highlight = rect.map { $0.offsetBy(dx: -bounds.minX, dy: -bounds.minY) }
      }
    }

    private static func pointer(primaryHeight: CGFloat) -> CGPoint {
      let location = NSEvent.mouseLocation
      return CGPoint(x: location.x, y: primaryHeight - location.y)
    }

    private static func kind(of selection: CaptureSelection) -> String {
      switch selection.target {
      case .window: "window"
      case .display: "display"
      case .area: "area"
      }
    }

    /// Ordinary app windows on screen, front to back, without this app's own. Frames need no
    /// Screen Recording permission; only titles do, and they are not read.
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
        return CaptureWindow(id: number, frame: frame)
      }
    }
  }

  private struct FrozenShot {
    let image: CGImage
    let frame: CGRect
  }

  @MainActor @Observable private final class ScrimModel {
    var highlight: CGRect?
    var frozen: FrozenShot?
  }

  private struct ScrimHost: View {
    let model: ScrimModel
    var body: some View {
      ZStack(alignment: .topLeading) {
        CaptureScrim(highlight: model.highlight)
        if let frozen = model.frozen {
          Image(decorative: frozen.image, scale: 1)
            .resizable()
            .frame(width: frozen.frame.width, height: frozen.frame.height)
            .offset(x: frozen.frame.minX, y: frozen.frame.minY)
            .allowsHitTesting(false)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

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
