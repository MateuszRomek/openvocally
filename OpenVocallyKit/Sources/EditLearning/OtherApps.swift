#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices

  struct RunningApp: Sendable, Hashable {
    let process: pid_t
    let bundleIdentifier: String?
    let bundle: URL?
    /// Tells it from a later app with the same process id.
    var launchDate: Date?
  }

  enum ReadFailure: Error {
    /// The app did not answer in time, or has no answer yet.
    case busy
    /// The element is gone, or its app is.
    case gone
    /// There is no such value.
    case missing
    /// The app answers with another error, or the field is one that is never read.
    case refused
  }

  enum FieldChange: Sendable {
    /// The text or the caret.
    case edited
    case focusMoved
    case destroyed
  }

  protocol Observation: AnyObject, Sendable {
    /// On the thread that began it.
    func end()
  }

  /// All that this module asks of other apps, so that a test can be the other app.
  protocol OtherApps: Sendable {
    var front: RunningApp? { get }
    /// Nil when no app has this process id.
    func app(_ process: pid_t) -> RunningApp?
    var isVoiceOverOn: Bool { get }
    var isSecureInputOn: Bool { get }
    func isBuiltOnChromium(_ app: RunningApp) -> Bool

    func value(_ name: String, of element: AXUIElement) throws(ReadFailure) -> CFTypeRef
    func value(_ name: String, at range: NSRange, of element: AXUIElement) throws(ReadFailure) -> CFTypeRef
    func isSettable(_ name: String, of element: AXUIElement) throws(ReadFailure) -> Bool
    func set(_ name: String, to isOn: Bool, of element: AXUIElement)

    /// Calls `onChange` on the calling thread, which needs a run loop. Nil when the field tells of no change.
    func observe(
      _ element: AXUIElement, in app: RunningApp, onChange: @escaping @Sendable (FieldChange) -> Void
    ) -> (any Observation)?
    /// Calls `onChange` on any thread with the app that came to the front.
    func observeFront(onChange: @escaping @Sendable (pid_t) -> Void) -> any Observation
  }

  extension OtherApps {
    /// Nil when the app names none, as an app built on Chromium does until it is woken.
    func focused(in app: RunningApp) throws(ReadFailure) -> AXUIElement? {
      do {
        return asElement(
          try value(kAXFocusedUIElementAttribute, of: AXUIElementCreateApplication(app.process)))
      } catch .missing, .refused {
        return nil
      }
    }
  }

  func asElement(_ value: CFTypeRef) -> AXUIElement? {
    // A cast to a Core Foundation type always succeeds, whatever the value is.
    CFGetTypeID(value) == AXUIElementGetTypeID() ? unsafeDowncast(value, to: AXUIElement.self) : nil
  }
#endif
