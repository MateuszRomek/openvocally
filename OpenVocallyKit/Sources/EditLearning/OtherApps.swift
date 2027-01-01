#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices

  struct RunningApp: Sendable, Equatable {
    let process: pid_t
    let bundleIdentifier: String?
    let bundle: URL?
  }

  enum ReadFailure: Error {
    /// The app did not answer in time, or has no answer yet.
    case busy
    /// The element is gone, or its app is.
    case gone
    /// The app gives no such thing, or the field is one that is never read.
    case refused
  }

  enum FieldChange: Sendable {
    /// The text or the caret.
    case edited
    case focusMoved
    case destroyed
  }

  protocol Observation: AnyObject {
    func end()
  }

  /// All that this module asks of other apps, so that a test can be the other app.
  protocol OtherApps: Sendable {
    var front: RunningApp? { get }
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
    /// Nil when there is none.
    func element(_ name: String, of element: AXUIElement) throws(ReadFailure) -> AXUIElement? {
      do {
        let value = try value(name, of: element)
        // A cast to a Core Foundation type always succeeds, whatever the value is.
        return CFGetTypeID(value) == AXUIElementGetTypeID()
          ? unsafeDowncast(value, to: AXUIElement.self) : nil
      } catch .refused {
        return nil
      }
    }

    /// Nil when the app names none, as an app built on Chromium does until it is woken.
    func focused(in app: RunningApp) throws(ReadFailure) -> AXUIElement? {
      try element(kAXFocusedUIElementAttribute, of: AXUIElementCreateApplication(app.process))
    }
  }
#endif
