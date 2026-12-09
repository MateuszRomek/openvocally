#if FEATURE_CAPTURE
  import CoreGraphics

  /// What the Capture key's overlay takes: a still image or a recording.
  public enum CaptureMode: String, Sendable, Equatable, CaseIterable {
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

  extension CaptureSelection.Target {
    /// Whether screen content listed when the overlay opened still serves a pick of this target.
    /// A window must not have moved or resized since, so `liveFrame` is its frame now, nil when
    /// it is gone. `leavingOut` must all be listed, this app's windows on screen now included.
    public func isServed(
      byWindows windows: [CGWindowID: CGRect], displays: Set<CGDirectDisplayID>, liveFrame: CGRect?,
      leavingOut: Set<CGWindowID>
    ) -> Bool {
      guard leavingOut.isSubset(of: windows.keys) else { return false }
      switch self {
      case .window(let id): return liveFrame != nil && windows[id] == liveFrame
      case .display(let id), .area(_, let id): return displays.contains(id)
      }
    }
  }
#endif
