#if FEATURE_CAPTURE
  import CoreGraphics
  import DictationCore

  /// A window the overlay can ring, in global top-left points.
  public struct CaptureWindow: Sendable, Equatable {
    public let id: CGWindowID
    public let frame: CGRect
    /// The owning app's name, when the window list gives it without Screen Recording.
    public let app: String?

    public init(id: CGWindowID, frame: CGRect, app: String? = nil) {
      self.id = id
      self.frame = frame
      self.app = app
    }
  }

  /// Turns pointer positions into a selection. Windows are front to back, displays and windows
  /// in global top-left points.
  public struct CaptureTargeting: Sendable {
    /// A press and release closer than this is a click, so a shaky click never takes a sliver.
    static let dragThreshold: CGFloat = 4

    public var windows: [CaptureWindow]

    /// A drag this short is a click: on release it takes the window or display, not an area.
    public static func isTooSmall(from start: CGPoint, to end: CGPoint) -> Bool {
      hypot(end.x - start.x, end.y - start.y) < dragThreshold
    }
    public var displays: [(id: CGDirectDisplayID, frame: CGRect)]

    public init(windows: [CaptureWindow], displays: [(id: CGDirectDisplayID, frame: CGRect)]) {
      self.windows = windows
      self.displays = displays
    }

    /// The frontmost window under the point, the one a click takes.
    public func window(at point: CGPoint) -> CaptureWindow? {
      windows.first { $0.frame.contains(point) }
    }

    public func display(at point: CGPoint) -> (id: CGDirectDisplayID, frame: CGRect)? {
      displays.first { $0.frame.contains(point) }
    }

    /// What a pick takes for the bar's target. Area: a drag, clipped to the display it started
    /// on; a drag under the threshold takes nothing. Window: the window under the release, nil
    /// over the desktop. Display: the display under the release.
    public func selection(
      from start: CGPoint, to end: CGPoint, mode: CaptureMode, target: CaptureTarget
    ) -> CaptureSelection? {
      switch target {
      case .area:
        guard let display = display(at: start), !Self.isTooSmall(from: start, to: end) else { return nil }
        let area = Self.area(from: start, to: end).intersection(display.frame)
        guard !area.isEmpty else { return nil }
        return CaptureSelection(mode: mode, target: .area(area, display: display.id))
      case .window, .display:
        return selection(at: end, mode: mode, target: target)
      }
    }

    /// What Return takes with the pointer at `point`: the highlighted window or display. An area
    /// needs a drag, so Return takes nothing there.
    public func selection(at point: CGPoint, mode: CaptureMode, target: CaptureTarget) -> CaptureSelection? {
      switch target {
      case .area: nil
      case .window: window(at: point).map { CaptureSelection(mode: mode, target: .window($0.id)) }
      case .display: display(at: point).map { CaptureSelection(mode: mode, target: .display($0.id)) }
      }
    }

    /// The region a selection takes, in global top-left points: what the overlay flashes.
    public func frame(of selection: CaptureSelection) -> CGRect? {
      switch selection.target {
      case .window(let id): windows.first { $0.id == id }?.frame
      case .display(let id): displays.first { $0.id == id }?.frame
      case .area(let area, _): area
      }
    }

    public static func area(from start: CGPoint, to end: CGPoint) -> CGRect {
      CGRect(
        x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
        height: abs(end.y - start.y))
    }
  }
#endif
