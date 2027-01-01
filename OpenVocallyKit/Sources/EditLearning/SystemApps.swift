#if FEATURE_LEARN_FROM_EDITS
  import AppKit
  import ApplicationServices
  import Carbon.HIToolbox

  struct SystemApps: OtherApps {
    /// Caps each question to an app that hangs.
    fileprivate static let timeout: Float = 0.25

    var front: RunningApp? {
      NSWorkspace.shared.frontmostApplication.map(RunningApp.init)
    }

    func app(_ process: pid_t) -> RunningApp? {
      NSRunningApplication(processIdentifier: process).map(RunningApp.init)
    }

    var isVoiceOverOn: Bool { NSWorkspace.shared.isVoiceOverEnabled }

    var isSecureInputOn: Bool { IsSecureEventInputEnabled() }

    /// Electron apps have their renderer in Frameworks, and browsers have it one framework deeper.
    func isBuiltOnChromium(_ app: RunningApp) -> Bool {
      guard let frameworks = app.bundle?.appending(path: "Contents/Frameworks") else { return false }
      let inside = Self.names(in: frameworks)
      let deeper = inside.filter { $0.hasSuffix(".framework") }
        .flatMap { Self.names(in: frameworks.appending(path: "\($0)/Helpers")) }
      return (inside + deeper).contains { $0.hasSuffix("(Renderer).app") }
    }

    private static func names(in folder: URL) -> [String] {
      let files = FileManager.default  // allowed: lists the bundle of an app
      return (try? files.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    // MARK: Questions

    func value(_ name: String, of element: AXUIElement) throws(ReadFailure) -> CFTypeRef {
      try Self.ask(element) { AXUIElementCopyAttributeValue(element, name as CFString, &$0) }
    }

    func value(_ name: String, at range: NSRange, of element: AXUIElement) throws(ReadFailure) -> CFTypeRef {
      var range = CFRange(location: range.location, length: range.length)
      guard let range = AXValueCreate(.cfRange, &range) else { throw .refused }
      return try Self.ask(element) {
        AXUIElementCopyParameterizedAttributeValue(element, name as CFString, range, &$0)
      }
    }

    func isSettable(_ name: String, of element: AXUIElement) throws(ReadFailure) -> Bool {
      AXUIElementSetMessagingTimeout(element, Self.timeout)
      var isSettable = DarwinBoolean(false)
      try Self.check(AXUIElementIsAttributeSettable(element, name as CFString, &isSettable))
      return isSettable.boolValue
    }

    /// ChatGPT answers that this is not implemented, and does it all the same.
    func set(_ name: String, to isOn: Bool, of element: AXUIElement) {
      AXUIElementSetMessagingTimeout(element, Self.timeout)
      AXUIElementSetAttributeValue(element, name as CFString, isOn ? kCFBooleanTrue : kCFBooleanFalse)
    }

    private static func ask(
      _ element: AXUIElement, _ question: (inout CFTypeRef?) -> AXError
    ) throws(ReadFailure) -> CFTypeRef {
      AXUIElementSetMessagingTimeout(element, timeout)
      var answer: CFTypeRef?
      try check(question(&answer))
      guard let answer else { throw .missing }
      return answer
    }

    private static func check(_ error: AXError) throws(ReadFailure) {
      switch error {
      case .success: break
      case .cannotComplete: throw .busy
      case .invalidUIElement: throw .gone
      case .noValue, .attributeUnsupported, .parameterizedAttributeUnsupported: throw .missing
      default: throw .refused
      }
    }

    // MARK: Changes

    func observe(
      _ element: AXUIElement, in app: RunningApp, onChange: @escaping @Sendable (FieldChange) -> Void
    ) -> (any Observation)? {
      AXUIElementSetMessagingTimeout(element, Self.timeout)
      return FieldObservation(of: element, in: app, onChange: onChange)
    }

    func observeFront(onChange: @escaping @Sendable (pid_t) -> Void) -> any Observation {
      FrontObservation(onChange: onChange)
    }
  }

  extension RunningApp {
    fileprivate init(_ app: NSRunningApplication) {
      self.init(
        process: app.processIdentifier, bundleIdentifier: app.bundleIdentifier, bundle: app.bundleURL,
        launchDate: app.launchDate)
    }
  }

  private final class FieldObservation: Observation, @unchecked Sendable {  // allowed: on one thread
    private let onChange: @Sendable (FieldChange) -> Void
    private var registered: [(observer: AXObserver, element: AXUIElement, name: CFString)] = []

    init?(
      of element: AXUIElement, in app: RunningApp, onChange: @escaping @Sendable (FieldChange) -> Void
    ) {
      self.onChange = onChange
      // A web page in Safari is in a process of its own.
      var process: pid_t = 0
      AXUIElementGetPid(element, &process)
      guard register([kAXValueChangedNotification], of: element, in: process) else {
        end()
        return nil
      }
      register(
        [kAXSelectedTextChangedNotification, kAXUIElementDestroyedNotification], of: element, in: process)
      let owner = AXUIElementCreateApplication(app.process)
      AXUIElementSetMessagingTimeout(owner, SystemApps.timeout)
      register([kAXFocusedUIElementChangedNotification], of: owner, in: app.process)
    }

    @discardableResult
    private func register(_ names: [String], of element: AXUIElement, in process: pid_t) -> Bool {
      var new: AXObserver?
      let callback: AXObserverCallback = { _, _, name, context in
        guard let context else { return }
        let observation = Unmanaged<FieldObservation>.fromOpaque(context).takeUnretainedValue()
        switch name as String {
        case kAXFocusedUIElementChangedNotification: observation.onChange(.focusMoved)
        case kAXUIElementDestroyedNotification: observation.onChange(.destroyed)
        default: observation.onChange(.edited)
        }
      }
      guard AXObserverCreate(process, callback, &new) == .success, let observer = new else { return false }
      let context = Unmanaged.passUnretained(self).toOpaque()
      let taken = names.filter {
        AXObserverAddNotification(observer, element, $0 as CFString, context) == .success
      }
      guard !taken.isEmpty else { return false }
      CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
      registered += taken.map { (observer, element, $0 as CFString) }
      return true
    }

    func end() {
      for (observer, _, _) in registered {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
      }
      for (observer, element, name) in registered {
        // An app that hangs forgets the observer with its port.
        if AXObserverRemoveNotification(observer, element, name) == .cannotComplete { break }
      }
      registered = []
    }
  }

  private final class FrontObservation: Observation, @unchecked Sendable {  // allowed: never changes
    private let token: any NSObjectProtocol

    init(onChange: @escaping @Sendable (pid_t) -> Void) {
      token = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil
      ) { notification in
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if let app { onChange(app.processIdentifier) }
      }
    }

    func end() { NSWorkspace.shared.notificationCenter.removeObserver(token) }
  }
#endif
