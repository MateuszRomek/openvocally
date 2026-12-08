#if FEATURE_CAPTURE
  import CoreGraphics

  /// What the Capture key's overlay takes: a still image or a recording.
  public enum CaptureMode: Sendable, Equatable {
    case screenshot
    case video
  }

  /// What the user picked in the capture overlay. Rects are in global display points with the
  /// origin at the top left of the main display, as ScreenCaptureKit and the window list use.
  public struct CaptureSelection: Sendable, Equatable {
    public enum Target: Sendable, Equatable {
      case window(CGWindowID)
      case display(CGDirectDisplayID)
      case area(CGRect, display: CGDirectDisplayID)
    }

    public let mode: CaptureMode
    public let target: Target

    public init(mode: CaptureMode, target: Target) {
      self.mode = mode
      self.target = target
    }
  }
#endif
