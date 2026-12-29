#if DEBUG
  import Foundation

  /// One line of the harness output, as JSON.
  struct DictationRunResult: Encodable {
    let run: Int
    let fixture: String
    let mode: String
    let text: String
    let expected: String?
    let wordErrorRate: Double?
    let match: Bool
    /// Pastes since the previous dictation ended, so a late one from a cancelled dictation shows.
    let pastes: Int
    /// LB-01, press to the overlay showing the recording.
    let lb01Ms: Double?
    /// LB-02, release to the paste.
    let lb02Ms: Double?
    let failure: String?
  }

  /// The output line of a dictation the harness cancelled.
  struct CancelledRunResult: Encodable {
    /// The stage the scenario cancels in.
    let cancelled: DictationScenario.CancelStage
    let fixture: String
    let mode: String
    /// Every phase from the press on, without its details.
    let phases: [String]
    let pastes: Int
    /// `aborted` for a cancel, which shows no error.
    let failure: String?
  }
#endif
