import AppKit
import DictationCore
import OverlayCore
import os

private let logger = Logger(subsystem: "com.openvocally.app", category: "overlay")

/// The dictation pill: one `PillCore` and one fixed panel per display. The core decides every
/// scene and how it moves; this host only delivers events and draws the frames it returns.
@MainActor public final class PillHost {
  private var core = PillCore()
  private var panels: [CGDirectDisplayID: PillPanel] = [:]
  private let voice = VoiceMeter()
  private let thumbnails = PillThumbnails()
  private let watch = PointerWatch()
  /// The shape the core was last told the pointer is on. VoiceOver can open the list too, and a
  /// pointer that was never on it must not close it.
  private var hovered: HoverTarget?
  private var lastPointer = CGPoint.zero
  private var isRecording = false
  /// The display showing a visible scene, nil while hidden.
  private var shownOn: CGDirectDisplayID?
  private var announced: String?
  private var observers: [any NSObjectProtocol] = []
  /// Exist only while something waits on time or the scene is visible, so the idle app runs no
  /// timer.
  private var tick: Task<Void, Never>?
  private var follow: Task<Void, Never>?
  private var check: Task<Void, Never>?
  /// Runs while the pill keeps the pointer although nothing is left to press.
  private var hold: Task<Void, Never>?
  /// The cursor in global screen points, swappable so a Debug harness can aim at a display
  /// without moving the real cursor.
  private let pointer: @MainActor () -> CGPoint
  private let isPressed: @MainActor () -> Bool
  private let reduceMotion: Bool?
  private let appearance: NSAppearance.Name?
  private let separateSpaces: Bool?
  private let displays: @MainActor () -> [OverlayDisplay]

  /// `reduceMotion` forces the Reduce Motion variant on or off; nil follows the system.
  /// `appearance` forces the panels' appearance, such as Increase Contrast; nil follows the app.
  /// `separateSpaces` forces whether every display has a menu bar; nil follows the system.
  public convenience init(
    pointer: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation }, reduceMotion: Bool? = nil,
    appearance: NSAppearance.Name? = nil, separateSpaces: Bool? = nil
  ) {
    self.init(
      displays: OverlayDisplay.connected, pointer: pointer, reduceMotion: reduceMotion,
      appearance: appearance, separateSpaces: separateSpaces)
  }

  /// `displays` lists the primary display first. `isPressed` says whether a mouse button is down.
  init(
    displays: @escaping @MainActor () -> [OverlayDisplay], pointer: @escaping @MainActor () -> CGPoint,
    isPressed: @escaping @MainActor () -> Bool = { NSEvent.pressedMouseButtons != 0 },
    reduceMotion: Bool? = nil, appearance: NSAppearance.Name? = nil, separateSpaces: Bool? = nil
  ) {
    self.displays = displays
    self.pointer = pointer
    self.isPressed = isPressed
    self.reduceMotion = reduceMotion
    self.appearance = appearance
    self.separateSpaces = separateSpaces
  }

  /// The display showing a visible scene and its panel's window number, for a Debug harness
  /// that captures that window alone.
  public var shownPanel: (display: CGDirectDisplayID, window: Int)? {
    guard let shownOn, let panel = panels[shownOn] else { return nil }
    return (shownOn, panel.panel.windowNumber)
  }

  var windows: [CGDirectDisplayID: NSPanel] { panels.mapValues(\.panel) }
  var drawings: [CGDirectDisplayID: PillDrawing] { panels.mapValues(\.model.drawing) }
  var isWaiting: Bool { tick != nil || follow != nil || check != nil || watch.isRunning }
  var isWatchingPointer: Bool { watch.isRunning }
  var shapes: [CGDirectDisplayID: PillShapes] { panels.mapValues(\.shapes) }
  var images: [String: NSImage] { thumbnails.images }
  var voiceLevel: Double { voice.level }

  var onCaptureRequest: (@MainActor (CaptureRequest) -> Void)?
  /// Swappable, so a test can read what VoiceOver is told.
  var announce: @MainActor (String, NSAccessibilityPriorityLevel) -> Void = {
    NSAccessibility.announce($0, priority: $1)
  }

  #if FEATURE_LEARN_FROM_EDITS
    var onOfferPress = OfferActions()
    /// The pill took an event, which may have covered the offer or moved the pointer onto it.
    var onOfferChange: @MainActor () -> Void = {}
    /// The pill is drawn in another place or size.
    var onOfferMove: @MainActor () -> Void = {}

    /// Draws `offer` under everything else the pill has to say. nil takes it away.
    func show(_ offer: WordOffer?) {
      aim()
      send(.offer(offer))
    }

    /// The offer as drawn now, nil while something else covers it. `highlight` is the word's, in global
    /// screen points.
    var shownOffer: (highlight: CGRect, window: NSPanel, isHovered: Bool)? {
      guard let shownOn, let panel = panels[shownOn], case .offer(let line) = panel.model.drawing.content,
        case .offer = core.scene.lead, let pill = panel.shapes.pill
      else { return nil }
      return (panel.panel.onScreen(line.highlight(in: pill)), panel.panel, core.isHovered)
    }
  #endif

  /// Where the pill and its drop or open list are drawn now, in global top-left points, for a Debug
  /// harness that aims a pointer at them.
  public var shownShapes: (pill: CGRect?, drop: CGRect?) {
    guard let shownOn, let panel = panels[shownOn], let primary = displays().first else { return (nil, nil) }
    let origin = CGPoint(x: panel.panel.frame.minX, y: primary.screen.frame.maxY - panel.panel.frame.maxY)
    return (
      panel.shapes.pill?.offsetBy(dx: origin.x, dy: origin.y),
      panel.shapes.drop?.offsetBy(dx: origin.x, dy: origin.y)
    )
  }

  /// The displays whose panel draws a visible scene, for a Debug harness that proves at most
  /// one display shows the pill.
  public var drawnDisplays: [CGDirectDisplayID] {
    panels.filter { $0.value.model.drawing.isShown }.keys.sorted()
  }

  /// Builds a panel for every display and draws a recording frame into each while invisible,
  /// so the first press pays for neither the backing store nor the text and symbol caches. Measures
  /// the copy too, so no later scene pays for that.
  public func prewarm() {
    observeScreens()
    PillCopyWidths.prewarm()
    rebuild()
  }

  /// Synchronous: on return the new frame is laid out and drawn into the panel, so only the
  /// compositor's next frame remains (LB-01).
  public func show(_ phase: DictationPhase) {
    aim()
    send(.dictation(phase))
  }

  /// Shows a gallery sample in the real panels, for a Debug harness. What a sample waits for, the
  /// harness waits for: `meter` with silence turns a video's voice into its clock.
  public func show(_ sample: PillSample) {
    aim()
    for event in sample.events where event != .tick && event != .level(0) { send(event) }
  }

  /// One reading of the voice's loudness in 0...1. Only while the pill records, so a stray one
  /// after release costs nothing. Most change no scene and stop at the core.
  public func meter(loudness: Float) {
    guard isRecording else { return }
    voice.hear(loudness)
    let frames = core.send(.level(loudness), at: .now())
    if !frames.isEmpty { draw(frames) }
  }

  private func aim() {
    if panels.isEmpty { rebuild() }
    if let display = pointerDisplay(), display != core.pointerDisplay {
      send(.pointer(movedOnto: display))
    }
  }

  func send(_ event: PillEvent) {
    let frames = core.send(event, at: .now())
    let records = core.scene.lead == .voice(.recording)
    // Cleared at both ends, because the next press shows the voice before its recording starts.
    if records != isRecording { voice.hear(0) }
    isRecording = records
    // The frame may take the shape from under the pointer.
    if !core.scene.takesPointer { holdPointer() }
    draw(frames)
    track()
    scheduleTick()
    #if FEATURE_LEARN_FROM_EDITS
      onOfferChange()
    #endif
  }

  private func draw(_ frames: [CGDirectDisplayID: PillFrame]) {
    let now = Date.now
    let hostNow = HostTime.now()
    for (display, frame) in frames {
      guard let panel = panels[display] else {
        logger.notice("Overlay skipped: no panel for display \(display, privacy: .public)")
        continue
      }
      panel.model.drawing = PillDrawing(frame, after: panel.model.drawing, now: now, hostNow: hostNow)
      panel.draw()
    }
    if !frames.isEmpty { announceIfNew() }
  }

  private func track() {
    if core.scene == .hidden { stopFollowing() } else { startFollowing() }
    let visible = core.scene == .hidden ? nil : core.activeDisplay
    defer { trackPointer() }
    guard visible != shownOn else { return }
    let old = shownOn
    shownOn = visible
    switch (old, visible) {
    case (nil, let to?):
      logger.notice("Overlay shown on display \(to, privacy: .public)")
      checkVisible(on: to)
    case (_?, let to?):
      logger.notice("Overlay moved to display \(to, privacy: .public)")
      checkVisible(on: to)
    case (_?, nil):
      logger.notice("Overlay hidden")
      check?.cancel()
      check = nil
    case (nil, nil):
      break
    }
  }

  private func trackPointer() {
    if !core.isHovered { hovered = nil }
    guard core.scene.takesPointer else {
      thumbnails.stop()
      forgetImages()
      if hold == nil || !core.scene.isPressable { stopWatching() }
      return
    }
    thumbnails.load(core.scene.drop?.captures ?? [])
    guard !watch.isRunning || hold != nil else { return takePointer() }
    hold?.cancel()
    hold = nil
    watch.start { [weak self] in self?.pointerMoved() }
    pointerMoved()
  }

  /// When the last thing to press goes on a click, the second click of a double click would land in
  /// the app below. So the pill keeps the pointer until it moves off the shape or can no longer
  /// double-click, even if the shape is gone from under it.
  private func holdPointer() {
    guard hold == nil, watch.isRunning, core.scene.isPressable, let shownOn, let panel = panels[shownOn],
      !panel.panel.ignoresMouseEvents
    else { return }
    panel.model.pointer = nil
    hold = Task { [weak self] in
      try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
      guard !Task.isCancelled else { return }
      self?.stopWatching()
    }
  }

  private func stopWatching() {
    guard watch.isRunning else { return }
    hold?.cancel()
    hold = nil
    watch.stop()
    takePointer()
  }

  private func forgetImages() {
    guard core.scene.drop == nil, !panels.values.contains(where: { $0.shapes.drop != nil }) else { return }
    thumbnails.clear()
  }

  /// Runs at every move, and once when there is first something to press, so a pointer that already
  /// rests there counts. After that a shape that moves under a resting pointer, such as a list that
  /// loses its last row, leaves the hover as it is.
  func pointerMoved() {
    guard watch.isRunning, !isPressed() else { return }
    lastPointer = pointer()
    let target = targetUnderPointer
    if hold != nil {
      if target == nil { stopWatching() }
      return
    }
    let left = hovered
    hovered = target
    takePointer()
    guard target != left else { return }
    if let left { send(.leave(left)) }
    if let target { send(.hover(target)) }
  }

  private var targetUnderPointer: HoverTarget? {
    guard let shownOn, let panel = panels[shownOn] else { return nil }
    return panel.target(at: pointer())
  }

  /// Lets the one panel under the pointer take it, and only while a drawn shape is there. While a
  /// button is down nothing changes, so a drag that crosses the pill stays with the window it began in.
  private func takePointer() {
    guard hold == nil else { return }
    let isOn = watch.isRunning
    guard !isOn || !isPressed() else { return }
    let point = isOn ? pointer() : nil
    for (id, panel) in panels { panel.takePointer(at: id == shownOn ? point : nil) }
  }

  private func scheduleTick() {
    tick?.cancel()
    tick = nil
    guard let deadline = core.nextDeadline else { return }
    let delay = max(.zero, deadline.duration(since: .now()))
    tick = Task { [weak self] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      self?.send(.tick)
    }
  }

  /// The panel never takes focus, so VoiceOver would miss a notice or an offer unless it is announced.
  private func announceIfNew() {
    let label: String
    let priority: NSAccessibilityPriorityLevel
    switch core.scene.lead {
    case .notice(let notice)?: (label, priority) = (notice.alert().accessibilityLabel, .high)
    #if FEATURE_LEARN_FROM_EDITS
      case .offer(let offer)?:
        guard offer.step == .offered else { return }
        (label, priority) = (offer.question, .medium)
    #endif
    default:
      announced = nil
      return
    }
    guard label != announced else { return }
    announced = label
    announce(label, priority)
  }

  /// The display under the pointer, else the primary display, which always has a menu bar.
  private func pointerDisplay() -> CGDirectDisplayID? {
    let displays = displays()
    let target = display(at: pointer(), in: displays) ?? displays.first?.id
    if target == nil { logger.notice("Overlay skipped: no display") }
    return target
  }

  private func display(at point: CGPoint, in displays: [OverlayDisplay]) -> CGDirectDisplayID? {
    Displays.display(containing: point, in: displays.map { (id: $0.id, frame: $0.screen.frame) })
  }

  private func startFollowing() {
    guard follow == nil else { return }
    follow = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        self?.followCursor()
      }
    }
  }

  private func stopFollowing() {
    follow?.cancel()
    follow = nil
    check?.cancel()
    check = nil
  }

  private func followCursor() {
    if watch.isRunning, pointer() != lastPointer { pointerMoved() }
    guard let to = display(at: pointer(), in: displays()), to != core.pointerDisplay
    else { return }
    send(.pointer(movedOnto: to))
  }

  /// A shown pill the user cannot see leaves no trace in the log on its own. Once the scene has
  /// had time to appear, this records what the window server reports for the panel, and the
  /// display of the cursor and of the focused window.
  private func checkVisible(on id: CGDirectDisplayID) {
    check?.cancel()
    check = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(500))
      guard !Task.isCancelled, let self, self.shownOn == id, let pillPanel = self.panels[id]
      else { return }
      let panel = pillPanel.panel
      let displays = self.displays()
      let panelDisplay = self.display(
        at: CGPoint(x: panel.frame.midX, y: panel.frame.midY), in: displays)
      let cursorDisplay = self.display(at: self.pointer(), in: displays)
      let focusDisplay = Displays.focusedWindowCentre().flatMap { self.display(at: $0, in: displays) }
      logger.notice(
        """
        Overlay check on display \(id, privacy: .public): visible \(pillPanel.isShown, privacy: .public), \
        unoccluded \(panel.occlusionState.contains(.visible), privacy: .public), \
        on active Space \(panel.isOnActiveSpace, privacy: .public), \
        panel display \(panelDisplay.map(String.init) ?? "none", privacy: .public), \
        cursor display \(cursorDisplay.map(String.init) ?? "none", privacy: .public), \
        focused window display \(focusDisplay.map(String.init) ?? "none", privacy: .public)
        """)
    }
  }

  /// Idempotent: keeps panels whose display still exists, drops the rest and prewarms new ones,
  /// then tells the core which displays have a menu bar, which moves the scene off a display
  /// that disappeared.
  private func rebuild() {
    let displays = displays()
    // `NSStatusBar.system.thickness` reports 22 where the menu bar is 30, so the main menu's
    // height is the fallback for a menu bar that leaves no gap.
    let reported = NSApplication.shared.mainMenu?.menuBarHeight ?? 0
    let fallback = reported > 0 ? reported : OverlayMetrics.menuBarFallbackHeight
    let ids = Set(displays.map(\.id))
    for (id, panel) in panels where !ids.contains(id) {
      panel.panel.orderOut(nil)
      panels[id] = nil
    }
    let increasesContrast = increasesContrast
    for display in displays {
      if let panel = panels[display.id] {
        panel.place(on: display.screen, fallbackMenuBarHeight: fallback)
      } else {
        let panel = PillPanel(
          voice: voice, thumbnails: thumbnails, reduceMotion: reduceMotion,
          increasesContrast: increasesContrast, screen: display.screen, fallbackMenuBarHeight: fallback,
          actions: actions)
        panel.onShapes = { [weak self] in
          self?.takePointer()
          self?.forgetImages()
          #if FEATURE_LEARN_FROM_EDITS
            self?.onOfferMove()
          #endif
        }
        panel.onPointer = { [weak self] in self?.pointerMoved() }
        panel.panel.appearance = appearance.flatMap(NSAppearance.init(named:))
        panel.prewarm()
        panels[display.id] = panel
      }
    }
    // Without separate Spaces only the primary display, which comes first, has a menu bar.
    let hasSeparateSpaces = separateSpaces ?? NSScreen.screensHaveSeparateSpaces
    send(.displays(withMenuBar: hasSeparateSpaces ? ids : Set(displays.prefix(1).map(\.id))))
  }

  private var actions: PillActions {
    let send: (PillEvent) -> Void = { [weak self] in self?.send($0) }
    let request: (CaptureRequest) -> Void = { [weak self] in self?.onCaptureRequest?($0) }
    #if FEATURE_LEARN_FROM_EDITS
      let offer = OfferActions(
        edit: { [weak self] in self?.onOfferPress.edit() }, add: { [weak self] in self?.onOfferPress.add() })
      return PillActions(send: send, request: request, offer: offer)
    #else
      return PillActions(send: send, request: request)
    #endif
  }

  /// The panels' hosting views do not always hear of the system setting.
  private var increasesContrast: Bool {
    switch appearance {
    case nil: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    case .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua: true
    default: false
    }
  }

  private func observeScreens() {
    guard observers.isEmpty else { return }
    let handler: @Sendable (Notification) -> Void = { [weak self] _ in
      MainActor.assumeIsolated { self?.rebuild() }
    }
    observers = [
      NotificationCenter.default.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main,
        using: handler),
      NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: handler),
      NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self else { return }
          for panel in self.panels.values { panel.model.increasesContrast = self.increasesContrast }
        }
      },
    ]
  }
}
