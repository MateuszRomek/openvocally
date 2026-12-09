#if FEATURE_CAPTURE
  import DictationCore
  import Testing

  @testable import Hotkeys

  private let optionS = KeyEvent.down(.s, [.option])

  private func matcher(phase: DictationPhase, enabled: Bool = true) -> HotkeyMatcher {
    var matcher = HotkeyMatcher(bindings: .defaults)
    matcher.setCaptureEnabled(enabled)
    matcher.phaseDidChange(to: phase)
    return matcher
  }

  struct CaptureKeyTests {
    @Test func defaultIsOptionS() {
      #expect(HotkeyBindings.defaults.trigger(for: .capture) == .chord(KeyChord(.s, [.option])))
    }

    @Test(arguments: [DictationPhase.starting(.toggle), .recording(.toggle)])
    func firesDuringToggleDictation(phase: DictationPhase) {
      var m = matcher(phase: phase)
      #expect(m.handle(optionS) == .capture)
      #expect(m.handle(.up(.s, [.option])) == Verdict(.consume))
    }

    @Test(arguments: [
      DictationPhase.idle, .starting(.pushToTalk), .recording(.pushToTalk), .stopping, .transcribing,
      .pasting,
      .complete,
    ])
    func reachesTheFocusedAppOutsideToggleDictation(phase: DictationPhase) {
      var m = matcher(phase: phase)
      #expect(m.handle(optionS) == .pass)
      #expect(m.handle(.up(.s, [.option])) == .pass)
    }

    @Test func reachesTheFocusedAppWithTheSwitchOff() {
      var m = matcher(phase: .recording(.toggle), enabled: false)
      #expect(m.handle(optionS) == .pass)
    }

    @Test func doubleTapBindingFiresOnlyWhenArmed() throws {
      let bindings = try HotkeyBindings.defaults.replacing(.capture, with: .doubleTap(.control))
      var armed = HotkeyMatcher(bindings: bindings)
      armed.setCaptureEnabled(true)
      armed.phaseDidChange(to: .recording(.toggle))
      var idle = HotkeyMatcher(bindings: bindings)
      idle.setCaptureEnabled(true)
      #expect(doubleTap(&armed))
      #expect(!doubleTap(&idle))
    }

    @Test func pressGoesToCaptureKeysNotToDictation() async {
      let hotkeys = Hotkeys(bindings: .defaults, isTrusted: { true }, install: { _ in true })
      hotkeys.setCaptureEnabled(true)
      hotkeys.phaseDidChange(to: .recording(.toggle))
      _ = hotkeys.handle(optionS)
      hotkeys.stop()
      var dictation: [DictationCommand] = []
      for await stamped in hotkeys.events { dictation.append(stamped.command) }
      var presses = 0
      for await _ in hotkeys.captureKeys { presses += 1 }
      #expect(dictation.isEmpty)
      #expect(presses == 1)
    }

    private func doubleTap(_ m: inout HotkeyMatcher) -> Bool {
      let t0 = HostTime(ticks: 0)
      let held = KeyEvent.flags(.control)
      let none = KeyEvent.flags([])
      return [held, none, held, none].map { m.handle($0, at: t0) }.contains(where: \.capture)
    }
  }
#endif

#if FEATURE_CAPTURE
  import DictationCore
  import Testing

  @testable import Hotkeys

  private func liveBar(up: Bool, phase: DictationPhase = .recording(.toggle)) -> HotkeyMatcher {
    var matcher = HotkeyMatcher(bindings: .defaults)
    matcher.setCaptureEnabled(true)
    matcher.phaseDidChange(to: phase)
    matcher.setCaptureBarUp(up)
    return matcher
  }

  struct CaptureBarKeyTests {
    static let keys: [(KeyCode, CaptureBarKey)] = [
      (.s, .mode(.screenshot)), (.v, .mode(.video)), (.a, .target(.area)), (.w, .target(.window)),
      (.d, .target(.display)), (.return, .confirm), (.escape, .close),
    ]

    @Test func barKeysAreConsumedWhileTheBarIsUp() {
      for (code, key) in Self.keys {
        var m = liveBar(up: true)
        #expect(m.handle(.down(code, [])) == .bar(key))
        #expect(m.handle(.down(code, [], isAutorepeat: true)) == Verdict(.consume))
        #expect(m.handle(.up(code, [])) == Verdict(.consume))
      }
    }

    @Test func barKeysTypeWhileTheBarIsDown() {
      for (code, _) in Self.keys where code != .escape {
        var m = liveBar(up: false)
        #expect(m.handle(.down(code, [])) == .pass)
        #expect(m.handle(.up(code, [])) == .pass)
      }
    }

    @Test func escCancelsTheDictationWhenTheBarIsDown() {
      var m = liveBar(up: false)
      #expect(m.handle(.down(.escape, [])).emits == [.cancel])
    }

    @Test func modifiedLettersReachTheAppWithTheBarUp() {
      var m = liveBar(up: true)
      #expect(m.handle(.down(.s, [.command])) == .pass)
    }

    @Test func aBarLeftUpAfterTheDictationEndsTakesNothing() {
      var m = liveBar(up: true)
      m.phaseDidChange(to: .transcribing)
      #expect(m.handle(.down(.s, [])) == .pass)
      m.phaseDidChange(to: .recording(.toggle))
      #expect(m.handle(.down(.v, [])) == .pass)
    }

    @Test func commandReportsHintsOnlyWhileTheBarIsUp() {
      var up = liveBar(up: true)
      let down = up.handle(.modifiersChanged(HeldKeys(.leftCommand)))
      #expect(down.bar == .commandHeld(true) && down.disposition == .pass)
      #expect(up.handle(.modifiersChanged([])).bar == .commandHeld(false))
      var hidden = liveBar(up: false)
      #expect(hidden.handle(.modifiersChanged(HeldKeys(.leftCommand))).bar == nil)
    }

    @Test func barKeysGoToTheirOwnStream() async {
      let hotkeys = Hotkeys(bindings: .defaults, isTrusted: { true }, install: { _ in true })
      hotkeys.setCaptureEnabled(true)
      hotkeys.phaseDidChange(to: .recording(.toggle))
      hotkeys.setCaptureBarUp(true)
      _ = hotkeys.handle(.down(.w, []))
      hotkeys.stop()
      var keys: [CaptureBarKey] = []
      for await press in hotkeys.barKeys { keys.append(press.key) }
      #expect(keys == [.target(.window)])
    }
  }
#endif
