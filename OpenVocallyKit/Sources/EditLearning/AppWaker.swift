#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices
  import DictationCore

  /// Turns on the Accessibility of apps built on Chromium, which name no focused field until then, and puts
  /// it back.
  struct AppWaker {
    static let attribute = "AXEnhancedUserInterface"
    /// An app is put back this long after the last dictation into it.
    static let rest: Duration = .seconds(20 * 60)

    /// The apps turned on here, with the last dictation into each.
    private var woken: [pid_t: HostTime] = [:]

    var nextDeadline: HostTime? { woken.values.min()?.advanced(by: Self.rest) }

    mutating func wake(_ app: RunningApp, in apps: any OtherApps, at now: HostTime) {
      guard woken[app.process] != nil || isAsleep(app, in: apps) else { return }
      if woken.updateValue(now, forKey: app.process) == nil {
        apps.set(Self.attribute, to: true, of: AXUIElementCreateApplication(app.process))
      }
    }

    /// False also when the app does not say, because then nobody knows what to put back.
    private func isAsleep(_ app: RunningApp, in apps: any OtherApps) -> Bool {
      do {
        let element = AXUIElementCreateApplication(app.process)
        return try apps.focused(in: app) == nil && apps.isBuiltOnChromium(app)
          && apps.value(Self.attribute, of: element) as? Bool == false
      } catch {
        return false
      }
    }

    mutating func putBackRested(in apps: any OtherApps, at now: HostTime) {
      putBack(in: apps) { $0.advanced(by: Self.rest) <= now }
    }

    mutating func putBackAll(in apps: any OtherApps) {
      putBack(in: apps) { _ in true }
    }

    private mutating func putBack(in apps: any OtherApps, where isDue: (HostTime) -> Bool) {
      for (process, last) in woken where isDue(last) {
        woken[process] = nil
        // VoiceOver needs it on, and turns it off itself.
        if !apps.isVoiceOverOn {
          apps.set(Self.attribute, to: false, of: AXUIElementCreateApplication(process))
        }
      }
    }
  }
#endif
