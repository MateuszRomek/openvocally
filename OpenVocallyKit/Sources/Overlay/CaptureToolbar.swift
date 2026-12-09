#if FEATURE_CAPTURE
  import AppKit
  import DesignSystem
  import DictationCore
  import OverlayCore
  import SwiftUI
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "capture")
  private let signposter = OSSignposter(subsystem: "com.openvocally.app", category: "latency")

  /// Where the user left the bar on each display, as an offset from its visible frame's origin.
  public struct CaptureBarPositions: Sendable {
    public var offset: @Sendable @MainActor (CGDirectDisplayID) -> CGPoint?
    public var save: @Sendable @MainActor (CGPoint?, CGDirectDisplayID) -> Void

    public init(
      offset: @escaping @Sendable @MainActor (CGDirectDisplayID) -> CGPoint?,
      save: @escaping @Sendable @MainActor (CGPoint?, CGDirectDisplayID) -> Void
    ) {
      self.offset = offset
      self.save = save
    }

    public static let unsaved = CaptureBarPositions(offset: { _ in nil }, save: { _, _ in })
  }

  /// The Capture key's toolbar and its overlay. The key opens both, armed with the last mode and
  /// target; a pick closes them. The bar's panel never becomes key: its letters come from the
  /// hotkey tap through `handle(_:)`, so the app being dictated into keeps the keyboard.
  @MainActor public final class CaptureToolbar {
    public let overlay = CaptureOverlay()
    public private(set) var state: CaptureBarState
    /// A pick by click, drag or Return, before the bar closes.
    public var onSelect: (CaptureSelection) -> Void = { _ in }
    /// The bar went up or down: the hotkey tap takes its keys only while it is up.
    public var onShownChange: (Bool) -> Void = { _ in }
    /// Mode or target changed: kept for the next press.
    public var onChoice: (CaptureMode, CaptureTarget) -> Void = { _, _ in }
    private let positions: CaptureBarPositions
    private var panel: NSPanel?
    private let model = CaptureBarModel()
    private var closing: Task<Void, Never>?

    public init(mode: CaptureMode, target: CaptureTarget, positions: CaptureBarPositions = .unsaved) {
      state = CaptureBarState(mode: mode, target: target)
      self.positions = positions
      overlay.onSelect = { [weak self] selection in self?.picked(selection) }
    }

    public var isShown: Bool { state.isShown }

    /// Off once the dictation has its one video.
    public var offersVideo: Bool {
      get { state.offersVideo }
      set {
        state.offersVideo = newValue
        sync()
      }
    }

    /// `pressedAt` is the Capture key's press, the start of CAP-01.
    public func open(pressedAt: HostTime) {
      closing?.cancel()
      state.open()
      sync()
      let panel = panel ?? makePanel()
      place(panel)
      panel.orderFrontRegardless()
      panel.displayIfNeeded()
      overlay.show(mode: state.mode, target: state.target)
      let ms = HostTime.now().milliseconds(since: pressedAt)
      signposter.emitEvent("CAP-01", "ms=\(ms, format: .fixed(precision: 2), privacy: .public)")
      onShownChange(true)
    }

    /// Hides the bar and the overlay; a video's red edge stays. Safe when already closed.
    public func close() {
      closing?.cancel()
      let wasShown = state.isShown
      state.close()
      sync()
      panel?.orderOut(nil)
      overlay.dismiss()
      if wasShown { onShownChange(false) }
    }

    /// A key from the hotkey tap or a click on the bar.
    public func handle(_ key: CaptureBarKey) {
      let before = (state.mode, state.target)
      switch state.apply(key) {
      case .none: break
      case .confirm: overlay.confirm()
      case .closed:
        close()
        return
      }
      sync()
      if before != (state.mode, state.target) {
        overlay.show(mode: state.mode, target: state.target)
        onChoice(state.mode, state.target)
      }
    }

    /// One pick per press: the bar closes once the pick has flashed.
    private func picked(_ selection: CaptureSelection) {
      onSelect(selection)
      state.close()
      sync()
      onShownChange(false)
      closing = Task {
        try? await Task.sleep(for: CaptureStyle.pickCloseDelay)
        guard !Task.isCancelled else { return }
        panel?.orderOut(nil)
        overlay.dismiss()
      }
    }

    private func sync() {
      model.video = state.mode == .video
      model.target = state.target
      model.showsHints = state.showsHints
      model.offersVideo = state.offersVideo
    }

    private func makePanel() -> NSPanel {
      model.choose = { [weak self] item in self?.handle(Self.key(for: item)) }
      model.capture = { [weak self] in self?.handle(.confirm) }
      model.close = { [weak self] in self?.handle(.close) }
      model.drag = { [weak self] event in self?.drag(event) }
      let hosting = FirstMouseHostingView(rootView: CaptureBarRoot(model: model))
      let size = hosting.fittingSize
      let panel = NonActivatingPanel.overlay(size: size)
      panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
      panel.ignoresMouseEvents = false
      panel.sharingType = .none
      hosting.frame = NSRect(origin: .zero, size: size)
      panel.contentView = hosting
      self.panel = panel
      return panel
    }

    /// Bottom centre of the display under the pointer, or where the user left it there.
    private func place(_ panel: NSPanel) {
      let screen = Self.pointerScreen()
      let visible = screen.visibleFrame
      let size = panel.frame.size
      let origin =
        screen.displayID.flatMap(positions.offset).map {
          CGPoint(x: visible.minX + $0.x, y: visible.minY + $0.y)
        }
        ?? CGPoint(x: visible.midX - size.width / 2, y: visible.minY)
      panel.setFrameOrigin(Self.clamp(origin, size: size, in: visible))
    }

    /// Moves the bar in a tracking loop on its panel, so nothing activates and the overlay sees no
    /// events. A double click puts it back at bottom centre.
    private func drag(_ down: NSEvent) {
      guard let panel else { return }
      var screen = panel.screen ?? Self.pointerScreen()
      if down.clickCount == 2 {
        if let id = screen.displayID { positions.save(nil, id) }
        place(panel)
        return
      }
      let start = NSEvent.mouseLocation
      let startOrigin = panel.frame.origin
      panel.trackEvents(
        matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking
      ) {
        event, stop in
        let point = NSEvent.mouseLocation
        screen = NSScreen.screens.first { $0.frame.contains(point) } ?? screen
        let wanted = CGPoint(x: startOrigin.x + point.x - start.x, y: startOrigin.y + point.y - start.y)
        panel.setFrameOrigin(Self.clamp(wanted, size: panel.frame.size, in: screen.visibleFrame))
        if event?.type == .leftMouseUp { stop.pointee = true }
      }
      let visible = screen.visibleFrame
      if let id = screen.displayID {
        positions.save(CGPoint(x: panel.frame.minX - visible.minX, y: panel.frame.minY - visible.minY), id)
      }
      logger.notice("Capture bar moved")
    }

    static func clamp(_ origin: CGPoint, size: CGSize, in visible: CGRect) -> CGPoint {
      CGPoint(
        x: min(max(origin.x, visible.minX), max(visible.minX, visible.maxX - size.width)),
        y: min(max(origin.y, visible.minY), max(visible.minY, visible.maxY - size.height)))
    }

    private static func pointerScreen() -> NSScreen {
      let point = NSEvent.mouseLocation
      return NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    static func key(for item: CaptureBarItem) -> CaptureBarKey {
      switch item {
      case .screenshot: .mode(.screenshot)
      case .video: .mode(.video)
      case .area: .target(.area)
      case .window: .target(.window)
      case .display: .target(.display)
      }
    }

    static func item(for target: CaptureTarget) -> CaptureBarItem {
      switch target {
      case .area: .area
      case .window: .window
      case .display: .display
      }
    }
  }

  @MainActor @Observable private final class CaptureBarModel {
    var video = false
    var target = CaptureTarget.area
    var showsHints = false
    var offersVideo = true
    var choose: (CaptureBarItem) -> Void = { _ in }
    var capture: () -> Void = {}
    var close: () -> Void = {}
    var drag: (NSEvent) -> Void = { _ in }
  }

  private struct CaptureBarRoot: View {
    let model: CaptureBarModel
    var body: some View {
      CaptureBar(
        video: model.video, target: CaptureToolbar.item(for: model.target), showsHints: model.showsHints,
        offersVideo: model.offersVideo,
        increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? true : nil,
        choose: model.choose, capture: model.capture, close: model.close, drag: model.drag)
    }
  }

  /// Takes the first click in a panel that never becomes key; with `hitRect`, clicks outside it
  /// fall through to the windows below.
  final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    var hitRect: (() -> CGRect)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
      if let hitRect, !hitRect().contains(convert(point, from: superview)) { return nil }
      return super.hitTest(point)
    }
  }
#endif
