#if DEBUG
  import DesignSystem
  import Overlay
  import SwiftUI

  struct PillColumn: View {
    let title: String
    let samples: [PillSample]
    let reduceMotion: Bool
    let increasedContrast: Bool

    private static let thumbnail = CaptureStripSection.sample(width: 92, height: 60)
    private static let bands: [Float] = [0.4, 0.9, 0.6]

    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        Text(title).textStyle(.title3).fontWeight(.semibold)
        SectionTitle(text: reduceMotion ? "Pill, Reduce Motion" : "Pill")
        ForEach(samples) { sample in
          VStack(alignment: .leading, spacing: Space.xxs.points) {
            Text(sample.id).textStyle(.caption).foregroundStyle(.secondary)
            HStack(spacing: Space.xs.points) {
              ForEach(PillStage.allCases, id: \.self) { stage in
                PillPreview(
                  sample, on: stage, bands: Self.bands, thumbnail: Self.thumbnail,
                  reduceMotion: reduceMotion, increasedContrast: increasedContrast
                )
                .accessibilityLabel("\(sample.id), \(stage.rawValue)")
              }
            }
          }
        }
      }
      .padding(Space.l)
      .fixedSize()
      .background(.token(.windowBackground))
    }
  }
#endif
