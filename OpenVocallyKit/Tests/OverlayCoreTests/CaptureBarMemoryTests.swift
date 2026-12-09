#if FEATURE_CAPTURE
  import CoreGraphics
  import DictationCore
  import Foundation
  import OverlayCore
  import Testing

  struct CaptureBarMemoryTests {
    private func fresh() -> (CaptureBarMemory, UserDefaults) {
      let name = "CaptureBarMemoryTests-\(UUID().uuidString)"
      let defaults = UserDefaults(suiteName: name)!
      defaults.removePersistentDomain(forName: name)
      return (CaptureBarMemory(defaults), defaults)
    }

    @Test func startsOnScreenshotAndArea() {
      let (memory, _) = fresh()
      #expect(memory.mode == .screenshot && memory.target == .area)
    }

    @Test func keepsTheLastModeAndTargetAcrossInstances() {
      let (memory, defaults) = fresh()
      memory.save(mode: .video, target: .window)
      let again = CaptureBarMemory(defaults)
      #expect(again.mode == .video && again.target == .window)
    }

    @Test func keepsAPlacePerDisplayAndForgetsIt() {
      let (memory, _) = fresh()
      memory.save(CGPoint(x: 40, y: 12), on: 1)
      memory.save(CGPoint(x: 5, y: 6), on: 2)
      #expect(memory.offset(on: 1) == CGPoint(x: 40, y: 12))
      #expect(memory.offset(on: 2) == CGPoint(x: 5, y: 6))
      memory.save(nil, on: 1)
      #expect(memory.offset(on: 1) == nil)
      #expect(memory.offset(on: 3) == nil)
    }

    @Test func ignoresAStoredValueItDoesNotKnow() {
      let (memory, defaults) = fresh()
      defaults.set("gif", forKey: "captureBarMode")
      #expect(memory.mode == .screenshot)
    }
  }
#endif
