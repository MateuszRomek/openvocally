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
  private var dragStart: CGPoint?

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

  public mutating func pointerDown(at point: CGPoint) {
    guard case .picking = phase else { return }
    dragStart = point
  }

  /// The drag in progress, with the pointer at `point`.
  public func drag(to point: CGPoint) -> CaptureDrag? {
    dragStart.map { CaptureDrag(from: $0, to: point) }
  }

  /// Ends the drag. One pick per open; a drag that takes nothing leaves the overlay up.
  public mutating func pointerUp(
    at point: CGPoint, displays: [CGDirectDisplayID: CGRect]
  ) -> CaptureSelection? {
    defer { dragStart = nil }
    guard case .picking(let mode) = phase, let target = drag(to: point)?.target(on: displays) else {
      return nil
    }
    phase = mode == .video ? .recording : .idle
    return CaptureSelection(mode: mode, target: target)
  }

  /// The overlay closed, or the video ended.
  public mutating func reset() {
    self = CapturePicker()
  }
}

/// A pointer drag over the capture overlay.
public struct CaptureDrag: Sendable, Equatable {
  /// A press and release closer than this is a click, so a shaky click never takes a sliver.
  static let threshold: CGFloat = 4

  let start: CGPoint
  let end: CGPoint

  init(from start: CGPoint, to end: CGPoint) {
    self.start = start
    self.end = end
  }

  public var isTooSmall: Bool { hypot(end.x - start.x, end.y - start.y) < Self.threshold }

  public var area: CGRect {
    CGRect(
      x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x),
      height: abs(end.y - start.y))
  }

  /// The area, clipped to the display the drag started on; nil when it takes nothing.
  func target(on displays: [CGDirectDisplayID: CGRect]) -> CaptureSelection.Target? {
    guard !isTooSmall, let display = displays.first(where: { $0.value.contains(start) }) else { return nil }
    let clipped = area.intersection(display.value)
    guard !clipped.isEmpty else { return nil }
    return CaptureSelection.Target(clipped, display: display.key)
  }
}
