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
      #expect(m.handle(optionS) == Verdict(.consume, emit: .capture))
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
      #expect(doubleTap(&armed).contains(.capture))
      #expect(!doubleTap(&idle).contains(.capture))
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

    private func doubleTap(_ m: inout HotkeyMatcher) -> [DictationCommand] {
      let t0 = HostTime(ticks: 0)
      let held = KeyEvent.flags(.control)
      let none = KeyEvent.flags([])
      return [held, none, held].flatMap { m.handle($0, at: t0).emits } + m.handle(none, at: t0).emits
    }
  }
#endif
