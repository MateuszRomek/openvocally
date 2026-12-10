#if FEATURE_CAPTURE
  import CoreGraphics
  import DictationCore
  import Foundation
  import OverlayCore
  import Testing

  @testable import Overlay

  /// Each test owns a fixed suite named after it, so runs reuse one preferences file
  /// instead of leaving a new one behind each time.
  @MainActor final class CaptureToolbarTests {
    private var suites: [String] = []

    private func fresh(_ test: String = #function) -> (CaptureBarMemory, UserDefaults) {
      let name = "CaptureToolbarTests-\(test.prefix { $0 != "(" })"
      suites.append(name)
      let defaults = UserDefaults(suiteName: name)!
      defaults.removePersistentDomain(forName: name)
      return (CaptureBarMemory(defaults), defaults)
    }

    deinit {
      for name in suites { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    @Test func opensWithTheRememberedModeAndTarget() {
      let (memory, _) = fresh()
      memory.save(mode: .video, target: .window)
      let toolbar = CaptureToolbar(memory: memory)
      #expect(toolbar.state.mode == .video)
      #expect(toolbar.state.target == .window)
    }

    @Test func savesAChoiceAndADrag() {
      let (memory, defaults) = fresh()
      let toolbar = CaptureToolbar(memory: memory)
      toolbar.open(pressedAt: .now())
      toolbar.handle(.mode(.video))
      toolbar.handle(.target(.display))
      toolbar.close()
      toolbar.moved(to: CGPoint(x: 140, y: 60), in: CGRect(x: 100, y: 25, width: 800, height: 600), on: 7)

      let again = CaptureBarMemory(defaults)
      #expect(again.mode == .video)
      #expect(again.target == .display)
      #expect(again.offset(on: 7) == CGPoint(x: 40, y: 35))
    }
  }
#endif
