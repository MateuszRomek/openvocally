#if DEBUG
  import AppKit

  /// `-devDisplay main|secondary|<display id>` opens every titled window on that display, so
  /// scripts and parallel checkouts can run the app on a second display while someone works on
  /// the main one. Without the argument, or when the display isn't attached, windows open where
  /// AppKit puts them.
  @MainActor enum DevDisplay {
    private static var placed: Set<ObjectIdentifier> = []

    /// The chosen display, or nil when the argument is absent or names no attached display.
    static var screen: NSScreen? {
      guard let choice = UserDefaults.standard.string(forKey: "devDisplay") else { return nil }
      let screens = NSScreen.screens
      switch choice {
      case "main": return screens.first
      case "secondary": return screens.dropFirst().first
      default:
        guard let id = UInt32(choice) else { return nil }
        return screens.first { number(of: $0) == id }
      }
    }

    /// Moves each window once, the first time it updates while visible. A window the user
    /// drags afterwards stays where they put it; a closed and reopened one is placed again.
    static func install() {
      guard UserDefaults.standard.string(forKey: "devDisplay") != nil else { return }
      let center = NotificationCenter.default
      center.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { note in
        guard let window = note.object as? NSWindow else { return }
        MainActor.assumeIsolated { place(window) }
      }
      center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
        guard let window = note.object as? NSWindow else { return }
        MainActor.assumeIsolated { _ = placed.remove(ObjectIdentifier(window)) }
      }
    }

    private static func place(_ window: NSWindow) {
      guard window.isVisible, window.styleMask.contains(.titled), !(window is NSPanel),
        placed.insert(ObjectIdentifier(window)).inserted, let target = screen, window.screen != target
      else { return }
      let visible = target.visibleFrame
      let size = NSSize(
        width: min(window.frame.width, visible.width), height: min(window.frame.height, visible.height))
      window.setFrame(
        NSRect(
          origin: NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2), size: size),
        display: true)
    }

    private static func number(of screen: NSScreen) -> UInt32? {
      (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
  }
#endif
