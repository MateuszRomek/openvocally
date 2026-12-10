#if FEATURE_CAPTURE
  import Testing

  @testable import DictationCore

  private let press = HostTime(ticks: 1_000_000)
  private let release = HostTime(ticks: 2_000_000)
  private let shot = ScreenCapture(
    fileName: "20231114-221320-000-000000000001.png", kind: .screenshot, createdAt: 1)
  private let clip = ScreenCapture(
    fileName: "20231114-221321-000-000000000002.mp4", kind: .video(duration: .seconds(2)), createdAt: 2)

  struct DictationMachineCaptureTests {
    private func hello() throws -> Transcript { try #require(Transcript("hello")) }

    private func recordingWithCaptures() throws -> (DictationMachine, SessionID) {
      var machine = DictationMachine()
      _ = machine.handle(.command(.pushToTalkStart, at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.captureStarted(id))
      #expect(machine.handle(.screenshotPending(id, pick: 1)) == [])
      #expect(machine.handle(.screenCaptured(id, pick: 1, shot)) == [])
      #expect(machine.handle(.screenCaptured(id, pick: 2, clip)) == [])
      return (machine, id)
    }

    private func transcribing() throws -> (DictationMachine, SessionID) {
      var (machine, id) = try recordingWithCaptures()
      _ = machine.handle(.command(.pushToTalkStop, at: release))
      _ = machine.handle(.captureStopped(id, samples: [0.5]))
      return (machine, id)
    }

    private func pasting() throws -> (DictationMachine, SessionID) {
      var (machine, id) = try transcribing()
      _ = machine.handle(.transcribed(id, try hello()))
      _ = machine.handle(.processed(id, try hello()))
      return (machine, id)
    }

    private func savedCaptures(_ effects: [DictationEffect]) -> [ScreenCapture]? {
      effects.lazy.compactMap { if case .save(let entry) = $0 { entry.captures } else { nil } }.first
    }

    private func discarded(_ effects: [DictationEffect]) -> [ScreenCapture]? {
      effects.lazy.compactMap { if case .discardCaptures(let captures) = $0 { captures } else { nil } }.first
    }

    @Test func aPastedDictationSavesItsCapturesInOrder() throws {
      var (machine, id) = try pasting()
      let effects = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(100))))
      #expect(savedCaptures(effects) == [shot, clip])
      #expect(discarded(effects) == nil)
    }

    @Test func noSpeechDiscardsTheCaptures() throws {
      var (machine, id) = try transcribing()
      let effects = machine.handle(.failed(id, .noSpeech))
      #expect(discarded(effects) == [shot, clip])
      #expect(savedCaptures(effects) == nil)
    }

    @Test func aTranscriptionFailureDiscardsTheCaptures() throws {
      var (machine, id) = try transcribing()
      #expect(discarded(machine.handle(.failed(id, .transcriptionError))) == [shot, clip])
    }

    @Test func escBeforeThePasteDiscardsTheCaptures() throws {
      var (machine, _) = try recordingWithCaptures()
      let effects = machine.handle(.command(.cancel, at: release))
      #expect(discarded(effects) == [shot, clip])
      #expect(savedCaptures(effects) == nil)
    }

    @Test func escAfterThePasteStartedKeepsTextAndCaptures() throws {
      var (machine, id) = try pasting()
      _ = machine.handle(.manualPasteNeeded(id, at: release.advanced(by: .milliseconds(50))))
      let effects = machine.handle(.command(.cancel, at: release.advanced(by: .milliseconds(80))))
      #expect(savedCaptures(effects) == [shot, clip])
      #expect(discarded(effects) == nil)
    }

    @Test func aCaptureArrivingAfterThePasteStartedIsDiscardedAtOnce() throws {
      var (machine, id) = try pasting()
      let late = ScreenCapture(
        fileName: "20231114-221322-000-000000000003.png", kind: .screenshot, createdAt: 3)
      #expect(machine.handle(.screenCaptured(id, pick: 3, late)) == [.discardCaptures([late])])
    }

    @Test func aCaptureForAnEndedSessionIsDiscardedAtOnce() throws {
      var machine = DictationMachine()
      #expect(machine.handle(.screenCaptured(SessionID(raw: 9), pick: 1, shot)) == [.discardCaptures([shot])])
    }

    @Test func aDiscardedHoldDiscardsItsCaptures() throws {
      var machine = DictationMachine()
      _ = machine.handle(.command(.holdStart(trial: false), at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.screenCaptured(id, pick: 1, shot))
      #expect(
        machine.handle(.command(.holdAbort, at: release)) == [.cancelCapture(id), .discardCaptures([shot])])
    }

    /// Recording, then one pick in flight when the text is ready to paste.
    private func heldForAPick() throws -> (DictationMachine, SessionID) {
      var machine = DictationMachine()
      _ = machine.handle(.command(.toggle, at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.captureStarted(id))
      _ = machine.handle(.screenshotPending(id, pick: 1))
      _ = machine.handle(.command(.toggle, at: release))
      _ = machine.handle(.captureStopped(id, samples: [0.5]))
      _ = machine.handle(.transcribed(id, try hello()))
      #expect(
        machine.handle(.processed(id, try hello())) == [
          .expireCaptureWait(id, after: DictationMachine.captureWait)
        ])
      return (machine, id)
    }

    @Test func aPickJustBeforeTheStopHoldsThePasteUntilItIsSaved() throws {
      var (machine, id) = try heldForAPick()
      #expect(machine.handle(.screenCaptured(id, pick: 1, shot)) == [.pasteCaptures(id, try hello(), [shot])])
      #expect(machine.handle(.captureWaitExpired(id)) == [])
      let effects = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(200))))
      #expect(savedCaptures(effects) == [shot])
    }

    @Test func aFailedPickReleasesThePasteWithoutIt() throws {
      var (machine, id) = try heldForAPick()
      #expect(machine.handle(.screenCaptured(id, pick: 1, nil)) == [.paste(id, try hello())])
    }

    @Test func aStuckPickPastesAtTheTimeoutAndItsLateFileIsDeleted() throws {
      var (machine, id) = try heldForAPick()
      #expect(machine.handle(.captureWaitExpired(id)) == [.paste(id, try hello())])
      #expect(machine.handle(.screenCaptured(id, pick: 1, shot)) == [.discardCaptures([shot])])
      let effects = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .seconds(2))))
      #expect(savedCaptures(effects) == [])
    }

    @Test func escWithAPendingPickDeletesItWhenItLands() throws {
      var (machine, id) = try heldForAPick()
      let effects = machine.handle(.command(.cancel, at: release.advanced(by: .milliseconds(50))))
      #expect(savedCaptures(effects) == nil)
      #expect(
        !effects.contains {
          if case .paste = $0 { true } else if case .pasteCaptures = $0 { true } else { false }
        })
      #expect(machine.handle(.screenCaptured(id, pick: 1, shot)) == [.discardCaptures([shot])])
    }

    @Test func capturesKeepPickOrderWhenTheyFinishInReverse() throws {
      var machine = DictationMachine()
      _ = machine.handle(.command(.toggle, at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.captureStarted(id))
      _ = machine.handle(.screenshotPending(id, pick: 1))
      _ = machine.handle(.screenshotPending(id, pick: 2))
      _ = machine.handle(.screenCaptured(id, pick: 2, clip))
      _ = machine.handle(.screenCaptured(id, pick: 1, shot))
      _ = machine.handle(.command(.toggle, at: release))
      _ = machine.handle(.captureStopped(id, samples: [0.5]))
      _ = machine.handle(.transcribed(id, try hello()))
      #expect(machine.handle(.processed(id, try hello())) == [.pasteCaptures(id, try hello(), [shot, clip])])
      let effects = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(100))))
      #expect(savedCaptures(effects) == [shot, clip])
    }

    /// Recording, then a video pick still sealing when the text is ready to paste.
    private func heldForAVideo() throws -> (DictationMachine, SessionID) {
      var machine = DictationMachine()
      _ = machine.handle(.command(.toggle, at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.captureStarted(id))
      _ = machine.handle(.screenshotPending(id, pick: 1, isVideo: true))
      _ = machine.handle(.command(.toggle, at: release))
      _ = machine.handle(.captureStopped(id, samples: [0.5]))
      _ = machine.handle(.transcribed(id, try hello()))
      #expect(
        machine.handle(.processed(id, try hello())) == [
          .expireCaptureWait(id, after: DictationMachine.videoWait)
        ])
      return (machine, id)
    }

    @Test func aPendingVideoWaitsLongerThanAScreenshot() throws {
      #expect(DictationMachine.videoWait > DictationMachine.captureWait)
      var (machine, id) = try heldForAVideo()
      #expect(machine.handle(.screenCaptured(id, pick: 1, clip)) == [.pasteCaptures(id, try hello(), [clip])])
      let effects = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .seconds(3))))
      #expect(savedCaptures(effects) == [clip])
    }

    @Test func aVideoSealedAfterItsWaitIsDeleted() throws {
      var (machine, id) = try heldForAVideo()
      #expect(machine.handle(.captureWaitExpired(id)) == [.paste(id, try hello())])
      #expect(machine.handle(.screenCaptured(id, pick: 1, clip)) == [.discardCaptures([clip])])
      let effects = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .seconds(6))))
      #expect(savedCaptures(effects) == [])
    }

    @Test func screenshotsAndAVideoPasteInPickOrderOnceTheVideoSeals() throws {
      let later = ScreenCapture(
        fileName: "20231114-221322-000-000000000003.png", kind: .screenshot, createdAt: 3)
      var machine = DictationMachine()
      _ = machine.handle(.command(.toggle, at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.captureStarted(id))
      _ = machine.handle(.screenshotPending(id, pick: 1))
      _ = machine.handle(.screenshotPending(id, pick: 2, isVideo: true))
      _ = machine.handle(.screenshotPending(id, pick: 3))
      _ = machine.handle(.screenCaptured(id, pick: 3, later))
      _ = machine.handle(.screenCaptured(id, pick: 1, shot))
      _ = machine.handle(.command(.toggle, at: release))
      _ = machine.handle(.captureStopped(id, samples: [0.5]))
      _ = machine.handle(.transcribed(id, try hello()))
      #expect(
        machine.handle(.processed(id, try hello())) == [
          .expireCaptureWait(id, after: DictationMachine.videoWait)
        ])
      #expect(
        machine.handle(.screenCaptured(id, pick: 2, clip)) == [
          .pasteCaptures(id, try hello(), [shot, clip, later])
        ])
    }

    @Test func twoVideosInOneDictationBothPasteInPickOrder() throws {
      let second = ScreenCapture(
        fileName: "20231114-221323-000-000000000003.mp4", kind: .video(duration: .seconds(4)), createdAt: 3)
      var machine = DictationMachine()
      _ = machine.handle(.command(.toggle, at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.captureStarted(id))
      _ = machine.handle(.screenshotPending(id, pick: 1, isVideo: true))
      _ = machine.handle(.screenCaptured(id, pick: 1, clip))
      _ = machine.handle(.screenshotPending(id, pick: 2))
      _ = machine.handle(.screenCaptured(id, pick: 2, shot))
      _ = machine.handle(.screenshotPending(id, pick: 3, isVideo: true))
      _ = machine.handle(.command(.toggle, at: release))
      _ = machine.handle(.captureStopped(id, samples: [0.5]))
      _ = machine.handle(.transcribed(id, try hello()))
      #expect(
        machine.handle(.processed(id, try hello())) == [
          .expireCaptureWait(id, after: DictationMachine.videoWait)
        ])
      #expect(
        machine.handle(.screenCaptured(id, pick: 3, second)) == [
          .pasteCaptures(id, try hello(), [clip, shot, second])
        ])
    }

    @Test func aRemovedCaptureIsDeletedAndNeitherPastedNorSaved() throws {
      var (machine, id) = try recordingWithCaptures()
      #expect(machine.handle(.captureRemoved(id, fileName: shot.fileName)) == [.discardCaptures([shot])])
      #expect(machine.sessionCaptures == [clip])
      #expect(machine.handle(.captureRemoved(id, fileName: shot.fileName)) == [])
      _ = machine.handle(.command(.pushToTalkStop, at: release))
      _ = machine.handle(.captureStopped(id, samples: [0.5]))
      _ = machine.handle(.transcribed(id, try hello()))
      #expect(machine.handle(.processed(id, try hello())) == [.pasteCaptures(id, try hello(), [clip])])
      let effects = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(100))))
      #expect(savedCaptures(effects) == [clip])
    }

    @Test func aRemovalAfterThePasteStartedIsIgnored() throws {
      var (machine, id) = try pasting()
      #expect(machine.handle(.captureRemoved(id, fileName: shot.fileName)) == [])
    }

    @Test func escAfterThePasteStartedKeepsTheVideo() throws {
      var (machine, id) = try heldForAVideo()
      _ = machine.handle(.screenCaptured(id, pick: 1, clip))
      _ = machine.handle(.manualPasteNeeded(id, at: release.advanced(by: .seconds(2))))
      let effects = machine.handle(.command(.cancel, at: release.advanced(by: .seconds(3))))
      #expect(discarded(effects) == nil)
      #expect(savedCaptures(effects) == [clip])
    }
    @Test func pasteLastPastesTheCapturesThenTheText() throws {
      var (machine, id) = try pasting()
      _ = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(100))))
      let effects = machine.handle(.command(.pasteLast, at: release.advanced(by: .seconds(5))))
      let last = try #require(machine.currentSession)
      #expect(effects == [.pasteLastCaptures(last, try hello(), [shot, clip])])
      #expect(machine.handle(.pasted(last, target: nil, at: release.advanced(by: .seconds(6)))) == [])
      #expect(machine.phase == .idle)
    }

    @Test func pasteLastWithCapturesThatNeedsAManualPasteReturnsToIdle() throws {
      var (machine, id) = try pasting()
      _ = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(100))))
      _ = machine.handle(.command(.pasteLast, at: release.advanced(by: .seconds(5))))
      let last = try #require(machine.currentSession)
      #expect(machine.handle(.manualPasteNeeded(last, at: release.advanced(by: .seconds(6)))) == [])
      #expect(machine.phase == .idle)
    }

    @Test func pasteLastWithCapturesThatFailsReturnsToIdle() throws {
      var (machine, id) = try pasting()
      _ = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(100))))
      _ = machine.handle(.command(.pasteLast, at: release.advanced(by: .seconds(5))))
      let last = try #require(machine.currentSession)
      let effects = machine.handle(.failed(last, .pasteRuntimeError))
      #expect(effects.contains(.playCue(.error)))
      _ = machine.handle(.terminalDisplayEnded(last))
      #expect(machine.phase == .idle)
    }

    @Test func escOnANewerDictationKeepsThePreviousPairForPasteLast() throws {
      var (machine, id) = try pasting()
      _ = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(100))))
      _ = machine.handle(.command(.pushToTalkStart, at: release.advanced(by: .seconds(2))))
      let newer = try #require(machine.currentSession)
      _ = machine.handle(.captureStarted(newer))
      _ = machine.handle(.command(.cancel, at: release.advanced(by: .seconds(3))))
      _ = machine.handle(.captureStopped(newer, samples: []))
      _ = machine.handle(.terminalDisplayEnded(newer))
      #expect(machine.phase == .idle)
      let effects = machine.handle(.command(.pasteLast, at: release.advanced(by: .seconds(5))))
      let last = try #require(machine.currentSession)
      #expect(effects == [.pasteLastCaptures(last, try hello(), [shot, clip])])
    }

    @Test func pasteLastWithoutCapturesPastesTheTextAlone() throws {
      var machine = DictationMachine()
      _ = machine.handle(.command(.pushToTalkStart, at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.captureStarted(id))
      _ = machine.handle(.command(.pushToTalkStop, at: release))
      _ = machine.handle(.captureStopped(id, samples: [0.5]))
      _ = machine.handle(.transcribed(id, try hello()))
      _ = machine.handle(.processed(id, try hello()))
      _ = machine.handle(.pasted(id, target: nil, at: release.advanced(by: .milliseconds(100))))
      let effects = machine.handle(.command(.pasteLast, at: release.advanced(by: .seconds(5))))
      let last = try #require(machine.currentSession)
      #expect(effects == [.pasteLast(last, try hello())])
    }
  }
#endif
