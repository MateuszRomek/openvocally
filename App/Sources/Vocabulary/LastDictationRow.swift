#if FEATURE_VOCABULARY
  import DesignSystem
  import SwiftUI
  import Vocabulary

  /// The last dictation. A person picks what came out wrong and types what it should be.
  struct LastDictationRow: View {
    @Bindable var page: VocabularyPage
    let dictation: LastDictation
    @FocusState.Binding var focus: VocabularyFocus?

    var body: some View {
      VStack(alignment: .leading, spacing: Space.m.points) {
        DictationTextView(
          dictation: dictation.text, pick: page.pick, onPick: page.pick(_:),
          onFinish: { if page.pick != nil, page.changedTerm == nil { focus = .rightForm } })
        if page.pick == nil {
          Text(hint)
            .textStyle(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        } else if let term = page.changedTerm {
          changedPlace(term)
        } else {
          lesson
        }
      }
      .padding(.vertical, .xs)
      .motion(.windowReveal, value: page.effect)
      .onExitCommand(perform: page.clearPick)
      .task(id: page.lesson) { await page.foresee() }
    }

    private var hint: String {
      if let taught = page.taught {
        switch taught.effect {
        case .replaces: return "Learned “\(taught.term)”. The next dictation reads like this."
        case .isOrdinary: return "Learned “\(taught.term)”. \(Self.staysOrdinary(taught.heard))"
        case TeachingEffect.none?: return "Learned “\(taught.term)”. \(Self.staysUnmatched(taught.heard))"
        case nil: return "Learned “\(taught.term)”."
        }
      }
      if dictation.isNewReading { return "This is how it would read now." }
      return "Click a word that came out wrong, or drag over several."
    }

    private func changedPlace(_ term: String) -> some View {
      HStack(spacing: Space.s.points) {
        Text("Heard “\(page.heard ?? "")”").foregroundStyle(.secondary).lineLimit(1)
        Spacer(minLength: Space.s.points)
        Button("Edit “\(term)”", action: page.openChangedWord).appButton(size: .small)
        Button("Done", action: page.clearPick).appButton(.quiet, size: .small)
      }
    }

    private var lesson: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        HStack(spacing: Space.s.points) {
          Text(page.heard ?? "")
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 200, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
          Image(systemName: "arrow.right").foregroundStyle(.tertiary).accessibilityLabel("should be")
          TextField("What it should be", text: $page.right, prompt: Text("What it should be"))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .focused($focus, equals: .rightForm)
            .onSubmit(teach)
          Button("Teach", action: teach).appButton(.primary).disabled(page.lesson == nil)
          Button("Cancel", action: page.clearPick).appButton(.quiet)
        }
        switch page.effect {
        case .isOrdinary: ordinaryWord.transition(.opacity)
        case TeachingEffect.none?:
          Text(Self.staysUnmatched(page.heard ?? ""))
            .textStyle(.callout)
            .foregroundStyle(.secondary)
            .transition(.opacity)
        case .replaces, nil: EmptyView()
        }
      }
    }

    private var ordinaryWord: some View {
      HStack(spacing: Space.s.points) {
        Text(
          page.always
            ? "Replaces “\(page.heard ?? "")” even when you mean the ordinary word."
            : Self.staysOrdinary(page.heard ?? "")
        )
        .textStyle(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: Space.s.points)
        Toggle("Always replace", isOn: $page.always).switchStyle()
      }
    }

    private static func staysOrdinary(_ heard: String) -> String {
      heard.contains(" ")
        ? "“\(heard)” is made of ordinary words, so it stays as it is."
        : "“\(heard)” is an ordinary word, so it stays as it is."
    }

    private static func staysUnmatched(_ heard: String) -> String {
      "“\(heard)” is too short or too long to match, so it stays as it is."
    }

    private func teach() {
      Task { await page.teach() }
    }
  }
#endif
