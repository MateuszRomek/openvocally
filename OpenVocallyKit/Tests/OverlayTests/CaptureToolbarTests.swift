#if FEATURE_CAPTURE
  import CoreGraphics
  import DictationCore
  import Foundation
  import OverlayCore
  import Testing

  @testable import Overlay

  @MainActor struct CaptureToolbarTests {
    private func fresh() -> (CaptureBarMemory, UserDefaults) {
      let name = "CaptureToolbarTests-\(UUID().uuidString)"
      let defaults = UserDefaults(suiteName: name)!
      defaults.removePersistentDomain(forName: name)
      return (CaptureBarMemory(defaults), defaults)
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
      toolbar.state.open()
      _ = toolbar.apply(.mode(.video))
      _ = toolbar.apply(.target(.display))
      toolbar.moved(to: CGPoint(x: 140, y: 60), in: CGRect(x: 100, y: 25, width: 800, height: 600), on: 7)

      let again = CaptureBarMemory(defaults)
      #expect(again.mode == .video)
      #expect(again.target == .display)
      #expect(again.offset(on: 7) == CGPoint(x: 40, y: 35))
    }
  }
#endif
