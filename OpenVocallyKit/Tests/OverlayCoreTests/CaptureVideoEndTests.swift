import OverlayCore
import Synchronization
import Testing

struct CaptureVideoEndTests {
  /// A video that fails before it records never hears from its recorder.
  @Test func aFailedSaveEndsAVideoThatNeverRecorded() {
    let ends = Mutex(0)
    CaptureVideoEnd { ends.withLock { $0 += 1 } }.saveFinished(saved: false)
    #expect(ends.withLock { $0 } == 1)
  }

  @Test func aVideoEndsOnceWhenTheRecorderAndItsSaveBothReport() {
    let ends = Mutex(0)
    let end = CaptureVideoEnd { ends.withLock { $0 += 1 } }
    end()
    end.saveFinished(saved: false)
    end.saveFinished(saved: true)
    #expect(ends.withLock { $0 } == 1)
  }

  @Test func aSavedVideoLeavesTheEndToTheRecorder() {
    let ends = Mutex(0)
    let end = CaptureVideoEnd { ends.withLock { $0 += 1 } }
    end.saveFinished(saved: true)
    #expect(ends.withLock { $0 } == 0)
  }
}
