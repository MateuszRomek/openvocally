#if FEATURE_LEARN_FROM_EDITS
  import DictationCore
  import Paste

  extension DictationServices {
    /// Calls `report` with the text and the app of every dictation that was pasted, once its Command-V is
    /// posted. Paste Last and the person's own Command-V are not dictations.
    public mutating func onPasted(_ report: @escaping @Sendable (String, TargetApp?) -> Void) {
      let noted: @Sendable (PasteOutcome, Transcript, PasteKind) -> PasteOutcome = {
        outcome, transcript, kind in
        if kind == .dictation, case .pasted(let target, _) = outcome { report(transcript.text, target) }
        return outcome
      }
      paste = { [paste] in noted(await paste($0, $1), $0, $1) }
      if let pasteCaptures {
        self.pasteCaptures = { noted(await pasteCaptures($0, $1, $2), $0, $2) }
      }
    }
  }
#endif
