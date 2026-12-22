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
    #expect(m.handle(optionS).capture == .capture)
    #expect(m.handle(.down(.s, [.option], isAutorepeat: true)) == Verdict(.consume))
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
    return [held, none, held, none].map { m.handle($0, at: t0) }.contains { $0.capture == .capture }
  }
}

private func live(overlayUp: Bool) -> HotkeyMatcher {
  var matcher = matcher(phase: .recording(.toggle))
  matcher.setCaptureOverlayUp(overlayUp)
  return matcher
}

struct CaptureOverlayKeyTests {
  static let keys: [(KeyCode, CaptureKey)] = [
    (.s, .mode(.screenshot)), (.v, .mode(.video)), (.escape, .close),
  ]

  @Test func overlayKeysAreConsumedWhileItIsUp() {
    for (code, key) in Self.keys {
      var m = live(overlayUp: true)
      let down = m.handle(.down(code, []))
      #expect(down.capture == key && down.disposition == .consume && down.emits.isEmpty)
      #expect(m.handle(.down(code, [], isAutorepeat: true)) == Verdict(.consume))
      #expect(m.handle(.up(code, [])) == Verdict(.consume))
    }
  }

  @Test func otherKeysReachTheAppWithTheOverlayUp() {
    for code in [KeyCode.a, .w, .d, .return] {
      var m = live(overlayUp: true)
      #expect(m.handle(.down(code, [])) == .pass)
    }
    var m = live(overlayUp: true)
    #expect(m.handle(.down(.s, [.command])) == .pass)
  }

  @Test func theCaptureKeyStillFiresWithTheOverlayUp() {
    var m = live(overlayUp: true)
    #expect(m.handle(optionS).capture == .capture)
  }

  @Test func overlayKeysTypeWhileItIsDown() {
    for code in [KeyCode.s, .v] {
      var m = live(overlayUp: false)
      #expect(m.handle(.down(code, [])) == .pass)
      #expect(m.handle(.up(code, [])) == .pass)
    }
  }

  @Test func escCancelsTheDictationWhenTheOverlayIsDown() {
    var m = live(overlayUp: false)
    #expect(m.handle(.down(.escape, [])).emits == [.cancel])
  }

  @Test func anOverlayLeftUpAfterTheDictationEndsTakesNothing() {
    var m = live(overlayUp: true)
    m.phaseDidChange(to: .transcribing)
    #expect(m.handle(.down(.s, [])) == .pass)
    m.phaseDidChange(to: .recording(.toggle))
    #expect(m.handle(.down(.v, [])) == .pass)
  }

  @Test func captureKeysKeepTheirPressOrder() async {
    let hotkeys = Hotkeys(bindings: .defaults, isTrusted: { true }, install: { _ in true })
    hotkeys.setCaptureEnabled(true)
    hotkeys.phaseDidChange(to: .recording(.toggle))
    hotkeys.setCaptureOverlayUp(true)
    for event in [optionS, .down(.v, []), optionS, .down(.escape, [])] { _ = hotkeys.handle(event) }
    hotkeys.stop()
    var keys: [CaptureKey] = []
    for await (key, _) in hotkeys.captureKeys { keys.append(key) }
    #expect(keys == [.capture, .mode(.video), .capture, .close])
  }
}
