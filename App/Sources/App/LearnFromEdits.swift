#if FEATURE_LEARN_FROM_EDITS
  import DesignSystem
  import EditLearning
  import Foundation
  import Overlay
  import SwiftUI

  extension AppModel {
    static let learnFromEditsKey = "learnFromEdits"
    static let learnsFromEditsAtFirst = true

    /// Offers the words that the person fixes in a pasted dictation. It waits for `isAllowed`.
    func makeLearning() -> LearnerSwitch {
      // The pill does not exist yet.
      var host: WordOfferHost?
      let learning = LearnerSwitch(vocabulary: vocabulary.store) { [feedback] change in
        host = host ?? feedback.pill.map(WordOfferHost.init)
        guard let host else { return }
        host.draw(change)
        #if DEBUG
          LearnHarness.current?.drew(change, on: host)
        #endif
      }
      learning.isOn =
        UserDefaults.standard.object(forKey: Self.learnFromEditsKey) as? Bool ?? Self.learnsFromEditsAtFirst
      return learning
    }
  }

  extension WordOfferHost {
    fileprivate func draw(_ change: OfferChange) {
      switch change {
      case .show(let word, heardAs: let heard, at: let spot, let answer):
        onAnswer = answer
        show(word, heardAs: heard, at: spot)
      case .move(to: let spot): move(to: spot)
      case .check: check()
      case .hide(let atOnce): hide(atOnce: atOnce)
      }
    }
  }

  struct LearnFromEditsRow: View {
    static let title = "Learn from your fixes"

    let learning: LearnerSwitch
    @AppStorage(AppModel.learnFromEditsKey) private var isOn = AppModel.learnsFromEditsAtFirst

    var body: some View {
      SettingRow(
        Self.title,
        subtitle:
          "OpenVocally reads the field it pasted into to notice a word you fix. The text stays on your Mac."
      ) {
        Toggle(Self.title, isOn: $isOn).labelsHidden().switchStyle()
      }
      .onChange(of: isOn) { learning.isOn = isOn }
    }
  }
#endif
