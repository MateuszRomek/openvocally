#if FEATURE_CAPTURE
  import DesignSystem
  import SwiftUI

  /// Screen capture is on without Screen Recording. Shown only when dictation itself needs no
  /// setup, whose banner comes first.
  struct CaptureNotice: View {
    let model: AppModel

    var body: some View {
      if model.captureNeedsPermission, SetupStep(model) == nil {
        Banner(
          tone: .attention, title: "Screen capture needs permission",
          message: "Turn on Screen Recording for OpenVocally."
        ) {
          Button("Open Settings") { model.screen = .settings }
            .appButton(.primary, size: .small)
        }
      }
    }
  }
#endif
