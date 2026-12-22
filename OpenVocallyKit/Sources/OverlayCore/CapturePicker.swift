import CoreGraphics
import DictationCore

/// The Capture key's rules, with no UI. Points and rects are global top-left points.
public struct CapturePicker: Sendable, Equatable {
  public enum Phase: Sendable, Equatable {
    case idle
    /// The overlay is up and waits for a drag.
    case picking(CaptureMode)
    /// A video records, from its pick until `reset()`.
    case recording
  }

  /// What a key asks of the overlay.
  public enum Effect: Sendable, Equatable {
    case none
    case open
    case show(CaptureMode)
    case close
    case stopVideo
  }

  public private(set) var phase = Phase.idle
  /// The drag in progress, still at its start.
  private var pressed: CaptureDrag?

  public init() {}

  /// The mode never outlives the overlay: each open is a screenshot. A drag in progress
  /// survives a mode switch.
  public mutating func handle(_ key: CaptureKey) -> Effect {
    switch (phase, key) {
    case (.idle, .capture):
      phase = .picking(.screenshot)
      return .open
    case (.picking(let mode), .capture):
      return arm(mode.other)
    case (.recording, .capture):
      return .stopVideo
    case (.picking, .mode(let mode)):
      return arm(mode)
    case (.picking, .close):
      reset()
      return .close
    case (.idle, _), (.recording, _):
      return .none
    }
  }

  private mutating func arm(_ mode: CaptureMode) -> Effect {
    phase = .picking(mode)
    return .show(mode)
  }

  /// Starts a drag on the display under `point`, and none outside every display.
  public mutating func pointerDown(at point: CGPoint, displays: [CGDirectDisplayID: CGRect]) {
    guard case .picking = phase else { return }
    pressed = displays.first { $0.value.contains(point) }
      .map { CaptureDrag(display: $0.key, bounds: $0.value, start: point, end: point) }
  }

  /// The drag in progress, with the pointer at `point`.
  public func drag(to point: CGPoint) -> CaptureDrag? {
    var drag = pressed
    drag?.end = point
    return drag
  }

  /// Ends the drag. One pick per open; a drag that takes nothing leaves the overlay up.
  public mutating func pointerUp(at point: CGPoint) -> CaptureSelection? {
    defer { pressed = nil }
    guard case .picking(let mode) = phase, let drag = drag(to: point), !drag.isTooSmall else {
      return nil
    }
    phase = mode == .video ? .recording : .idle
    return CaptureSelection(mode: mode, target: .init(drag.area, display: drag.display))
  }

  /// The overlay closed, or the video ended.
  public mutating func reset() {
    self = CapturePicker()
  }
}

/// A pointer drag over the capture overlay, on the display it started on.
public struct CaptureDrag: Sendable, Equatable {
  /// A press and release closer than this is a click, so a shaky click never takes a sliver.
  static let threshold: CGFloat = 4

  let display: CGDirectDisplayID
  let bounds: CGRect
  let start: CGPoint
  var end: CGPoint

  /// What a release takes, clipped to the display.
  public var area: CGRect {
    CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
      height: abs(end.y - start.y)
    ).intersection(bounds)
  }

  /// A release takes nothing.
  public var isTooSmall: Bool {
    hypot(end.x - start.x, end.y - start.y) < Self.threshold || area.isEmpty
  }
}
