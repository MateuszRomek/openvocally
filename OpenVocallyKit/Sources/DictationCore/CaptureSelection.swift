import CoreGraphics

/// What the capture overlay takes: a still image or a recording.
public enum CaptureMode: String, Sendable, Equatable, CaseIterable {
  case screenshot
  case video

  public var other: CaptureMode { self == .video ? .screenshot : .video }
}

/// What the user picked in the capture overlay.
public struct CaptureSelection: Sendable, Equatable {
  /// An area of one display, in global points with the origin at the top left of the main
  /// display, as ScreenCaptureKit and the window list use.
  public struct Target: Sendable, Equatable {
    public let rect: CGRect
    public let display: CGDirectDisplayID

    public init(_ rect: CGRect, display: CGDirectDisplayID) {
      self.rect = rect
      self.display = display
    }
  }

  public let mode: CaptureMode
  public let target: Target
  /// The app under the area, named by the overlay at the pick.
  public var source: String?

  public init(mode: CaptureMode, target: Target) {
    self.mode = mode
    self.target = target
  }
}
