#if FEATURE_LEARN_FROM_EDITS
  import AppKit
  import DesignSystem
  import OverlayCore
  import SwiftUI

  /// The sizes of an offer at the word or in the pill.
  struct OfferForm: Equatable {
    let height: CGFloat
    let lead: CGFloat
    /// Around Add, also above and below it.
    let trail: CGFloat

    static let capsule = OfferForm(height: 28, lead: 12, trail: 4)
    static let pill = OfferForm(
      height: OverlayMetrics.pillHeight, lead: OverlayMetrics.pillInset,
      trail: OverlayMetrics.pillAnswerInset)

    var addHeight: CGFloat { height - 2 * trail }

    static let heardLimit: CGFloat = 100
    /// More than the old word gets, because this one is saved.
    static let wordLimit: CGFloat = 140
    /// Around the word, so its highlight and its text field have room.
    static let wordInset: CGFloat = 6
    static let wordHeight: CGFloat = 20
    /// A short word gets at least this much room while it is typed.
    static let typingWidth: CGFloat = 110
    static let gap: CGFloat = 8
    static let arrowWidth: CGFloat = 12
    static let arrowGap: CGFloat = 4
    static let addInset: CGFloat = 10
  }

  /// One offer on one line: the old word, an arrow, the word and Add. The widths are fixed here, so
  /// a long word truncates and Add always fits.
  struct OfferLine: Equatable {
    let form: OfferForm
    let offer: WordOffer
    let heardWidth: CGFloat
    let wordWidth: CGFloat

    static var wordFont: NSFont { .systemFont(ofSize: TextStyle.body.points, weight: .medium) }
    static let addWidth =
      measure("Add", .systemFont(ofSize: TextStyle.callout.points, weight: .semibold)) + 2
      * OfferForm.addInset

    init(_ offer: WordOffer, in form: OfferForm) {
      self.form = form
      self.offer = offer
      heardWidth = min(OfferForm.heardLimit, Self.measure(offer.heard, Self.wordFont))
      let typing = offer.step == .editing ? OfferForm.typingWidth : 0
      wordWidth = min(OfferForm.wordLimit, max(typing, Self.measure(offer.word, Self.wordFont)))
    }

    var width: CGFloat { beforeWord + wordWidth + 2 * OfferForm.wordInset + afterWord }

    private var beforeWord: CGFloat {
      form.lead + heardWidth + OfferForm.gap + OfferForm.arrowWidth + OfferForm.arrowGap
    }

    private var afterWord: CGFloat { OfferForm.gap + Self.addWidth + form.trail }

    /// Where the word's highlight is while the whole offer draws in `shape`, at every step of a move.
    func highlight(in shape: CGRect) -> CGRect {
      CGRect(
        x: shape.minX + beforeWord, y: shape.maxY - (form.height + OfferForm.wordHeight) / 2,
        width: max(0, shape.width - beforeWord - afterWord), height: OfferForm.wordHeight)
    }

    /// The text field goes before the line does, so the word is back.
    var leaving: OfferLine {
      var offer = offer
      offer.step = .offered
      return OfferLine(offer, in: form)
    }

    private static func measure(_ text: String, _ font: NSFont) -> CGFloat {
      ((text as NSString).size(withAttributes: [.font: font]).width + 1).rounded(.up)
    }
  }

  /// What a drawn offer reports.
  @MainActor struct OfferActions {
    var edit: () -> Void = {}
    var add: () -> Void = {}
  }

  extension EnvironmentValues {
    /// Draws the word as its text field would, where there is no field: in the Design Gallery.
    @Entry var drawsTypedWord = false
    /// The overlay's panels read the setting themselves, so their views don't get it from SwiftUI.
    @Entry var increasesOfferContrast = false
  }

  struct OfferLineView: View {
    let line: OfferLine
    let isStill: Bool
    let actions: OfferActions
    @Environment(\.increasesOfferContrast) private var increasesContrast

    var body: some View {
      let offer = line.offer
      HStack(spacing: 0) {
        Text(offer.heard).opacity(
          increasesContrast ? OverlayMetrics.offerContrast : OverlayMetrics.offerHeard
        )
        .frame(width: line.heardWidth, alignment: .leading)
        .accessibilityLabel("Heard \(offer.heard)")
        Image(systemName: "arrow.right").textStyle(.footnote).fontWeight(.semibold)
          .opacity(increasesContrast ? OverlayMetrics.offerContrast : OverlayMetrics.offerArrow)
          .frame(width: OfferForm.arrowWidth)
          .padding(.leading, OfferForm.gap)
          .padding(.trailing, OfferForm.arrowGap)
          .accessibilityHidden(true)
        // The capsule and the pill widen on the same spring.
        Sprung(line.wordWidth, on: isStill ? nil : Motion.pillResize.animation) { width in
          OfferedWord(line: line, width: width, isStill: isStill, edit: actions.edit)
        }
        AddButton(form: line.form, word: offer.word, isStill: isStill, action: actions.add)
      }
      .padding(.leading, line.form.lead)
      .frame(height: line.form.height)
      .textStyle(.body).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
      .foregroundStyle(Color(nsColor: .white))
      .fixedSize()
      .accessibilityElement(children: .contain)
    }
  }

  /// The word that will be added. A click opens `WordFieldPanel` over it.
  private struct OfferedWord: View {
    let line: OfferLine
    /// On its way to `line.wordWidth`.
    let width: CGFloat
    let isStill: Bool
    let edit: () -> Void
    @State private var isHovered = false
    @Environment(\.drawsTypedWord) private var drawsTypedWord

    var body: some View {
      let offer = line.offer
      let isEditing = offer.step == .editing
      let light = isEditing ? OverlayMetrics.pillPressed : isHovered ? OverlayMetrics.offerWordHovered : 0
      Button(action: edit) {
        Text(offer.word)
          .background(
            Color(nsColor: .white).opacity(isEditing && drawsTypedWord ? OverlayMetrics.offerSelection : 0)
          )
          // The text field comes and goes at once, and so does the word under it.
          .animation(nil) { $0.opacity(isEditing && !drawsTypedWord ? 0 : 1) }
          .frame(width: line.wordWidth, alignment: .leading)
          .padding(.leading, OfferForm.wordInset)
          .frame(width: width + 2 * OfferForm.wordInset, height: OfferForm.wordHeight, alignment: .leading)
          .background {
            Radius.small.shape.fill(Color(nsColor: .white))
              .animation(Motion.pillHover.resolved(reduceMotion: isStill)) { $0.opacity(light) }
          }
          .contentShape(Rectangle())
      }
      .buttonStyle(Undimmed())
      .disabled(isEditing)
      .onPointerInside {
        isHovered = $0
        ($0 ? NSCursor.iBeam : .arrow).set()
      }
      .accessibilityLabel(offer.word)
      .accessibilityHint("Changes the word before it is added")
      .accessibilityHidden(isEditing)
    }

    /// The system's styles dim a disabled label.
    private struct Undimmed: ButtonStyle {
      func makeBody(configuration: Configuration) -> some View { configuration.label }
    }
  }

  private struct AddButton: View {
    let form: OfferForm
    let word: String
    let isStill: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
      Button("Add", action: action)
        .buttonStyle(Filled(form: form, isHovered: isHovered, isStill: isStill))
        .onPointerInside { isHovered = $0 }
        .accessibilityLabel("Add \(word)")
    }

    /// The whole end of the line takes the click, not only the drawn button.
    private struct Filled: ButtonStyle {
      let form: OfferForm
      let isHovered: Bool
      let isStill: Bool

      func makeBody(configuration: Configuration) -> some View {
        let light =
          configuration.isPressed
          ? OverlayMetrics.offerAddPressed
          : isHovered ? OverlayMetrics.offerAddHovered : OverlayMetrics.offerAdd
        configuration.label
          .textStyle(.callout).fontWeight(.semibold)
          .frame(width: OfferLine.addWidth, height: form.addHeight)
          .background(Color(nsColor: .white).opacity(light), in: Capsule())
          .scaleEffect(configuration.isPressed && !isStill ? Motion.pressScale : 1)
          .padding(.leading, OfferForm.gap)
          .padding(.trailing, form.trail)
          .frame(height: form.height)
          .contentShape(Rectangle())
          .animation(Motion.press.resolved(reduceMotion: isStill), value: light)
      }
    }
  }
#endif
