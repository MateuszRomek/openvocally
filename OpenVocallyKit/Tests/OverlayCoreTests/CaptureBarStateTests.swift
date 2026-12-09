#if FEATURE_CAPTURE
  import DictationCore
  import OverlayCore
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

    @Test func afterTheOneVideoTheBarStaysOnScreenshot() {
      var bar = CaptureBarState(mode: .video, target: .area)
      bar.offersVideo = false
      bar.open()
      #expect(bar.mode == .screenshot)
      #expect(bar.apply(.mode(.video)) == .none)
      #expect(bar.mode == .screenshot)
    }
  }
#endif
