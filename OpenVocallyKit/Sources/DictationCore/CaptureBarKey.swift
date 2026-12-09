#if FEATURE_CAPTURE
  /// What the capture bar's pick takes: a dragged area, the window under the pointer or a display.
  public enum CaptureTarget: String, Sendable, Equatable, CaseIterable {
    case area
    case window
    case display
  }

  /// A key the hotkey matcher takes for the capture bar while it is up. These keys never reach
  /// the focused app; with the bar down they type as usual.
  public enum CaptureBarKey: Sendable, Equatable {
    case mode(CaptureMode)
    case target(CaptureTarget)
    /// Return: take the current highlight, or start recording it.
    case confirm
    /// Esc: the bar closes and the dictation goes on.
    case close
    /// ⌘ went down or up: the bar shows or hides its shortcut badges.
    case commandHeld(Bool)
  }
#endif
