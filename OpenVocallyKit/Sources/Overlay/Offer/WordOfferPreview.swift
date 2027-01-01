#if FEATURE_LEARN_FROM_EDITS
  import DesignSystem
  import OverlayCore
  import SwiftUI

  extension WordOffer {
    /// Every state the Design Gallery shows, at the word and in the pill.
    static let samples: [(name: String, offer: WordOffer)] = [
      ("Offer", sample("wersel", "Vercel")),
      ("Offer, typing", sample("wersel", "Vercel", .editing)),
      ("Offer, added", sample("wersel", "Vercel", .added)),
      ("Offer, one letter", sample("si", "C")),
      ("Offer, long word", long()), ("Offer, long word, typing", long(.editing)),
    ]

    private static func long(_ step: Step = .offered) -> WordOffer {
      sample(
        "konstantynopolitańczykowska brzęczyszczykiewicz", "Konstantynopolitańczykowska-Brzęczyszczykiewicz",
        step)
    }

    private static func sample(_ heard: String, _ word: String, _ step: Step = .offered) -> WordOffer {
      var offer = WordOffer(heard: heard, word: word)
      offer.step = step
      return offer
    }
  }

  /// Every offer at its word, without a panel, for the Design Gallery.
  public struct WordOfferPreview: View {
    public static let width = WordCapsuleView.canvas.width

    private let reduceMotion: Bool
    private let increasedContrast: Bool

    public init(reduceMotion: Bool = false, increasedContrast: Bool = false) {
      self.reduceMotion = reduceMotion
      self.increasedContrast = increasedContrast
    }

    public var body: some View {
      VStack(spacing: 0) {
        ForEach(WordOffer.samples, id: \.name) { sample in
          VStack(spacing: CapsulePlace.gap) {
            Text(sample.offer.word).textStyle(.body).lineLimit(1)
            WordCapsuleView(model: model(sample.offer))
              .frame(height: OfferForm.capsule.height)
              .accessibilityLabel(sample.name)
          }
          .padding(.vertical, Space.m)
        }
      }
      .frame(width: Self.width)
      .background(.token(.contentBackground))
      .environment(\.reduceMotionOverride, reduceMotion)
      .environment(\.drawsTypedWord, true)
    }

    private func model(_ offer: WordOffer) -> CapsuleModel {
      let model = CapsuleModel()
      model.drawing = CapsuleDrawing(line: OfferLine(offer, in: .capsule), isShown: true)
      model.increasesContrast = increasedContrast
      return model
    }
  }
#endif
