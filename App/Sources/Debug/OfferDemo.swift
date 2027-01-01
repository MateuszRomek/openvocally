#if DEBUG
  import AppKit
  import DictationCore
  import Overlay

  /// Offers a word at its place in `scripts/lib/offer-stage.swift`, a small window of another app.
  /// `-offerStage FILE` names the file where the stage writes what it shows.
  /// `.agents/skills/verify-openvocally/offer-focus.sh` starts both.
  ///
  /// By default the offers come one after another, at the word and in the pill, for a person to try.
  /// With `-offerResult FILE` it presses them itself and writes whether the stage kept its focus, its
  /// caret and its keys.
  @MainActor final class OfferDemo {
    private struct Stage: Decodable, Equatable {
      let pid: pid_t
      /// The app is active, its window is key and its text view has the keys.
      let hasKeys: Bool
      let isActive: Bool
      let caret: Int
      let text: String
      let word: CGRect
      let caretLine: CGRect

      var spot: WordSpot { WordSpot(word: word, caret: caretLine) }
    }

    private enum Way: String, CaseIterable {
      case enter = "Return"
      case escape = "Escape"
      case add = "Add"
    }

    private static let word = "Vercel"
    private let host: WordOfferHost
    private let file: URL
    private var answers: [WordOfferAnswer] = []
    private var failures: [String] = []

    init?(_ pill: PillHost) {
      guard let path = UserDefaults.standard.string(forKey: "offerStage") else { return nil }
      file = URL(filePath: path)
      host = WordOfferHost(pill: pill)
      host.onAnswer = { [weak self] in self?.answers.append($0) }
    }

    func run() async {
      if let result = UserDefaults.standard.string(forKey: "offerResult") {
        await check()
        let verdict = failures.isEmpty ? "PASS" : "FAIL"
        try? (failures + [verdict, ""]).joined(separator: "\n")
          .write(toFile: result, atomically: true, encoding: .utf8)
      } else {
        while !Task.isCancelled { for isAtWord in [true, false] { await offer(isAtWord: isAtWord) } }
      }
    }

    private var stage: Stage? {
      (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Stage.self, from: $0) }
    }

    private func wait(_ seconds: Double, until isDone: () -> Bool = { false }) async -> Bool {
      let end = ContinuousClock.now.advanced(by: .seconds(seconds))
      while !isDone() {
        guard ContinuousClock.now < end, !Task.isCancelled else { return false }
        try? await Task.sleep(for: .milliseconds(20))
      }
      return true
    }

    // MARK: To try by hand

    private func offer(isAtWord: Bool) async {
      guard await wait(1, until: { stage != nil }), let first = stage else { return }
      answers = []
      var spot = first.spot
      host.show(Self.word, heardAs: "wersel", at: isAtWord ? spot : nil)
      var left = 5.0
      while left > 0, !answers.contains(where: { if case .add = $0 { true } else { false } }) {
        _ = await wait(0.05)
        if let now = stage?.spot, now != spot {
          spot = now
          host.move(to: now)
        }
        switch answers.last {
        case .hover(true), .edit: left = 2
        default: left -= 0.05
        }
      }
      if left > 0 {
        host.check()
        _ = await wait(0.8)
      }
      host.hide()
      _ = await wait(1.5)
    }

    // MARK: The focus check

    private func check() async {
      guard await wait(8, until: { stage?.hasKeys == true }) else {
        return failures.append("the stage never got the keyboard, so nothing was checked")
      }
      guard CGPreflightPostEventAccess() else {
        return failures.append("the Dev app needs Accessibility to type into the stage")
      }
      for isAtWord in [true, false] {
        for way in Way.allCases { await check(way, isAtWord: isAtWord) }
      }
    }

    private func check(_ way: Way, isAtWord: Bool) async {
      func expect(_ isRight: Bool, _ what: String) {
        if !isRight {
          failures.append("\(isAtWord ? "at the word" : "in the pill"), \(way.rawValue): \(what)")
        }
      }
      guard let before = stage else { return expect(false, "the stage is gone") }
      answers = []
      host.show(Self.word, heardAs: "wersel", at: isAtWord ? before.spot : nil)
      _ = await wait(0.45)
      expect(isInFront(before), "showing the offer took the focus")
      if way == .add {
        host.click(.add)
      } else {
        host.click(.word)
        expect(
          await wait(0.6, until: { NSApp.keyWindow != nil }), "a click on the word did not take the keys")
        _ = await wait(0.1)
        expect(
          stage?.isActive == true && frontmost == before.pid, "the app in front did not stay active")
        type("x", 7, into: getpid())
        _ = await wait(0.1)
        way == .enter ? type("\r", 36, into: getpid()) : type("\u{1B}", 53, into: getpid())
      }
      let last: WordOfferAnswer =
        switch way {
        case .enter: .add("x")
        case .escape: .cancelEdit
        case .add: .add(Self.word)
        }
      expect(await wait(0.6, until: { answers.contains(last) }), "the answer did not come")
      expect(await wait(0.4, until: { stage?.hasKeys == true }), "the keys did not go back")
      expect(NSApp.keyWindow == nil && isInFront(before), "the app in front did not stay active")
      expect(stage?.caret == before.caret && stage?.text == before.text, "the caret or the text changed")
      type("q", 12, into: before.pid)
      expect(
        await wait(
          0.4, until: { stage?.caret == before.caret + 1 && stage?.text.count == before.text.count + 1 }),
        "the next key did not reach the app in front")
      host.hide(atOnce: true)
      _ = await wait(0.3)
    }

    private var frontmost: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    private func isInFront(_ before: Stage) -> Bool { stage?.hasKeys == true && frontmost == before.pid }

    /// Only the process named gets the key.
    private func type(_ key: String, _ code: CGKeyCode, into pid: pid_t) {
      for isDown in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown)
        let units = Array(key.utf16)
        event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        event?.flags = []
        event?.postToPid(pid)
      }
    }
  }
#endif
