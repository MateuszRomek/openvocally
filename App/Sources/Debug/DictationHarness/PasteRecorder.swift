#if DEBUG
  import DictationCore
  import Paste
  import Synchronization

  /// Takes the place of the paste: keeps the text and reports a paste at the moment it arrived,
  /// without touching the clipboard or posting a key.
  final class PasteRecorder: Sendable {
    struct Paste {
      let text: String
      let at: HostTime
    }

    private let pastes = Mutex<[Paste]>([])

    func paste(_ transcript: Transcript) -> PasteOutcome {
      let now = HostTime.now()
      record(transcript.text, at: now)
      return .pasted(target: nil, at: now)
    }

    /// Keeps a paste that really ran, with the moment its Cmd+V was posted.
    func record(_ text: String, at: HostTime) {
      pastes.withLock { $0.append(Paste(text: text, at: at)) }
    }

    /// The pastes since the last call.
    func take() -> [Paste] {
      pastes.withLock { pastes in
        defer { pastes = [] }
        return pastes
      }
    }
  }
#endif
