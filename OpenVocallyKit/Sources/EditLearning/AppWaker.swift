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
    private var woken: [RunningApp: HostTime] = [:]

    var nextDeadline: HostTime? { woken.values.min()?.advanced(by: Self.rest) }

    func hasWoken(_ app: RunningApp) -> Bool { woken[app] != nil }

    mutating func wake(_ app: RunningApp, in apps: any OtherApps, at now: HostTime) {
      guard hasWoken(app) || isAsleep(app, in: apps) else { return }
      if woken.updateValue(now, forKey: app) == nil {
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

    /// VoiceOver needs the apps on, so while it runs they get another rest.
    mutating func putBackRested(in apps: any OtherApps, at now: HostTime) {
      for (app, last) in woken where last.advanced(by: Self.rest) <= now {
        woken[app] = apps.isVoiceOverOn ? now : nil
        if woken[app] == nil { putBack(app, in: apps) }
      }
    }

    func putBackAll(in apps: any OtherApps) {
      if !apps.isVoiceOverOn { for app in woken.keys { putBack(app, in: apps) } }
    }

    /// Another app may have the process id by now.
    private func putBack(_ app: RunningApp, in apps: any OtherApps) {
      guard apps.app(app.process) == app else { return }
      apps.set(Self.attribute, to: false, of: AXUIElementCreateApplication(app.process))
    }
  }
#endif
