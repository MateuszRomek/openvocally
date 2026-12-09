#if FEATURE_CAPTURE
  import DictationCore

  /// The capture bar's state: shown or not, its mode and target, and whether ⌘ shows the
  /// shortcut badges. The Capture key opens it armed with the last mode and target.
  public struct CaptureBarState: Sendable, Equatable {
    /// What a key asks of the bar's owner beyond the state change.
    public enum Effect: Sendable, Equatable {
      case none
      /// Take the current highlight, or start recording it.
      case confirm
      case closed
    }

    public var mode: CaptureMode
    public var target: CaptureTarget
    public private(set) var isShown = false
    public private(set) var showsHints = false
    /// Off once the dictation has its one video: Video can't be chosen and the bar opens in Screenshot.
    public var offersVideo = true {
      didSet { if !offersVideo, mode == .video { mode = .screenshot } }
    }

    public init(mode: CaptureMode = .screenshot, target: CaptureTarget = .area) {
      self.mode = mode
      self.target = target
    }

    /// What a Capture key press does: stop a recording video, else close the bar or open it.
    public enum Press: Sendable, Equatable { case open, close, stopVideo }

    public func press(recordingVideo: Bool) -> Press {
      if recordingVideo { return .stopVideo }
      return isShown ? .close : .open
    }

    public mutating func open() {
      isShown = true
      showsHints = false
      if !offersVideo { mode = .screenshot }
    }

    /// A pick in the overlay: the bar closes. False when it was already closed, so a second
    /// pick while the first one flashes is dropped.
    public mutating func pick() -> Bool {
      guard isShown else { return false }
      close()
      return true
    }

    public mutating func close() {
      isShown = false
      showsHints = false
    }

    /// A bar key or a click on the bar. Ignored while the bar is down.
    public mutating func apply(_ key: CaptureBarKey) -> Effect {
      guard isShown else { return .none }
      switch key {
      case .mode(.video) where !offersVideo:
        return .none
      case .mode(let mode):
        self.mode = mode
      case .target(let target):
        self.target = target
      case .confirm:
        return .confirm
      case .close:
        close()
        return .closed
      case .commandHeld(let held):
        showsHints = held
      }
      return .none
    }
  }
#endif
