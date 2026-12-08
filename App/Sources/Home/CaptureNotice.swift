#if FEATURE_CAPTURE
  import DesignSystem
  import SwiftUI

  struct CaptureNotice: View {
    let model: AppModel

    var body: some View {
      if model.captureNeedsPermission {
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
