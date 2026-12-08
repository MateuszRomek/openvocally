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
      #expect(machine.handle(.screenCaptured(id, shot)) == [])
      #expect(machine.handle(.screenCaptured(id, clip)) == [])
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
      #expect(machine.handle(.screenCaptured(id, late)) == [.discardCaptures([late])])
    }

    @Test func aCaptureForAnEndedSessionIsDiscardedAtOnce() throws {
      var machine = DictationMachine()
      #expect(machine.handle(.screenCaptured(SessionID(raw: 9), shot)) == [.discardCaptures([shot])])
    }

    @Test func aDiscardedHoldDiscardsItsCaptures() throws {
      var machine = DictationMachine()
      _ = machine.handle(.command(.holdStart(trial: false), at: press))
      let id = try #require(machine.currentSession)
      _ = machine.handle(.screenCaptured(id, shot))
      #expect(
        machine.handle(.command(.holdAbort, at: release)) == [.cancelCapture(id), .discardCaptures([shot])])
    }
  }
#endif
