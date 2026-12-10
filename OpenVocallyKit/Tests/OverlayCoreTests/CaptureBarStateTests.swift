#if FEATURE_CAPTURE
  import DictationCore
  import OverlayCore
  import Synchronization
  import Testing

  struct CaptureBarStateTests {
    @Test func opensArmedWithTheLastModeAndTarget() {
      var bar = CaptureBarState(mode: .video, target: .window)
      bar.open()
      #expect(bar.isShown && bar.mode == .video && bar.target == .window)
    }

    @Test func keysSwitchModeAndTargetOnlyWhileShown() {
      var bar = CaptureBarState()
      #expect(bar.apply(.mode(.video)) == .none)
      #expect(bar.mode == .screenshot)
      bar.open()
      #expect(bar.apply(.mode(.video)) == .none)
      #expect(bar.apply(.target(.display)) == .none)
      #expect(bar.mode == .video && bar.target == .display)
    }

    @Test func returnConfirmsAndEscCloses() {
      var bar = CaptureBarState()
      bar.open()
      #expect(bar.apply(.confirm) == .confirm)
      #expect(bar.isShown)
      #expect(bar.apply(.close) == .closed)
      #expect(!bar.isShown)
      #expect(bar.apply(.confirm) == .none)
    }

    @Test func commandShowsHintsUntilReleasedOrClosed() {
      var bar = CaptureBarState()
      bar.open()
      _ = bar.apply(.commandHeld(true))
      #expect(bar.showsHints)
      _ = bar.apply(.commandHeld(false))
      #expect(!bar.showsHints)
      _ = bar.apply(.commandHeld(true))
      bar.close()
      bar.open()
      #expect(!bar.showsHints)
    }

    @Test func captureKeyOpensClosesAndStopsAVideo() {
      var bar = CaptureBarState()
      #expect(bar.press(recordingVideo: false) == .open)
      bar.open()
      #expect(bar.press(recordingVideo: false) == .close)
      bar.close()
      #expect(bar.press(recordingVideo: true) == .stopVideo)
    }

    @Test func aSecondPickWhileTheFirstFlashesIsDropped() {
      var bar = CaptureBarState()
      bar.open()
      let first = bar.pick()
      let second = bar.pick()
      #expect(first && !second && !bar.isShown)
    }

    /// CaptureFeature asks whether a video records now: one does from its pick until its end.
    /// Stop, discard, the cap and a failure all end it through `CaptureVideoEnd`.
    @Test func afterAVideoEndsTheKeyOpensTheBarStillOnVideo() {
      var bar = CaptureBarState(mode: .video, target: .display)
      var recording = false
      let end = CaptureVideoEnd {}
      bar.open()
      recording = true
      bar.close()
      #expect(bar.press(recordingVideo: recording) == .stopVideo)
      end()
      recording = false
      #expect(bar.press(recordingVideo: recording) == .open)
      bar.open()
      #expect(bar.isShown && bar.mode == .video && bar.target == .display)
      #expect(bar.apply(.mode(.video)) == .none && bar.mode == .video)
    }

    /// A video that fails before it records never hears from its recorder; its failed save ends
    /// it, so the next press opens the bar for another video.
    @Test func aVideoThatFailsBeforeRecordingStillEnds() {
      let ends = Mutex(0)
      var recording = true
      let end = CaptureVideoEnd { ends.withLock { $0 += 1 } }
      end.saveFinished(saved: false)
      if ends.withLock({ $0 }) == 1 { recording = false }
      let bar = CaptureBarState(mode: .video, target: .display)
      #expect(bar.press(recordingVideo: recording) == .open)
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
#endif
