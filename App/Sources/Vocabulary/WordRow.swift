#if FEATURE_VOCABULARY
  import DesignSystem
  import SwiftUI
  import Vocabulary

  /// A word of the vocabulary. It opens in place.
  struct WordRow: View {
    let page: VocabularyPage
    let word: VocabularyStore.Word
    @FocusState.Binding var focus: VocabularyFocus?
    let delete: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOpen: Bool { page.openWord == word.id }

    var body: some View {
      header
      if isOpen {
        WordDetail(store: page.store, word: word, focus: $focus, delete: delete)
          .id(WordDetail.ID(word: word.id))
      }
    }

    private var header: some View {
      HStack(spacing: Space.s.points) {
        Text(word.term).fontWeight(isOpen ? .semibold : .regular)
        Spacer(minLength: Space.l.points)
        if !isOpen {
          Text(word.soundsLike.joined(separator: ", "))
            .foregroundStyle(.secondary)
            .lineLimit(1)
          if word.always { Tag("Always") }
        }
        Image(systemName: "chevron.right")
          .imageScale(.small)
          .foregroundStyle(.tertiary)
          .rotationEffect(.degrees(isOpen ? 90 : 0))
      }
      .padding(.vertical, Space.s.points + Space.xxs.points)
      .contentShape(.rect)
      .background {
        if focus == .word(word.id) {
          Radius.small.shape.fill(.token(.selection))
            .padding(.horizontal, -Space.xs.points)
            .padding(.vertical, .xxs)
        }
      }
      .onTapGesture {
        focus = .word(word.id)
        toggle()
      }
      .focusable()
      .focusEffectDisabled()
      .focused($focus, equals: .word(word.id))
      .onKeyPress(keys: [.return, .space]) { _ in
        toggle()
        return .handled
      }
      .onMoveCommand(perform: move)
      .onDeleteCommand(perform: delete)
      .onExitCommand { if isOpen { toggle() } }
      .contextMenu {
        Button(isOpen ? "Close" : "Edit", action: toggle)
        Divider()
        Button("Delete Word", role: .destructive, action: delete)
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
      .accessibilityAction(.default, toggle)
      .accessibilityAction(named: "Delete Word", delete)
    }

    private func toggle() {
      withAnimation(Motion.windowUnfold.resolved(reduceMotion: reduceMotion)) {
        page.openWord = isOpen ? nil : word.id
      }
    }

    private func move(_ direction: MoveCommandDirection) {
      switch direction {
      case .up: focus = page.word(after: word.id, by: -1).map(VocabularyFocus.word) ?? .newWord
      case .down: page.word(after: word.id).map { focus = .word($0) }
      case .left where isOpen, .right where !isOpen: toggle()
      default: break
      }
    }
  }

  struct WordDetail: View {
    struct ID: Hashable { let word: VocabularyStore.Word.ID }

    let store: VocabularyStore
    let word: VocabularyStore.Word
    @FocusState.Binding var focus: VocabularyFocus?
    let delete: () -> Void
    @State private var term = ""
    @State private var spelling = ""
    @State private var problem: String?
    @FocusState private var spellingFocused: Bool

    var body: some View {
      VStack(alignment: .leading, spacing: Space.l.points) {
        LabeledContent("Word") {
          TextField("Word", text: $term)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 240)
            .focused($focus, equals: .term(word.id))
            .onSubmit(rename)
        }
        VStack(alignment: .leading, spacing: Space.s.points) {
          SectionHeader(title: "Sounds like", detail: "What you get when it comes out wrong.")
          if !word.soundsLike.isEmpty { spellings }
          TextField("Add a spelling", text: $spelling, prompt: Text("Add a spelling, then press Return"))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .focused($spellingFocused)
            .onSubmit(addSpelling)
        }
        if let problem {
          Label {
            Text(problem).textStyle(.callout).foregroundStyle(.secondary)
          } icon: {
            StatusIcon(.attention)
          }
          .transition(.opacity)
        }
        SettingRow(
          "Always replace",
          subtitle: "Also replaces an ordinary word that sounds the same, even when you mean it."
        ) {
          Toggle("Always replace", isOn: always).labelsHidden().switchStyle()
        }
        HStack {
          Spacer()
          Button("Delete Word", role: .destructive, action: delete).appButton(size: .small)
        }
      }
      .padding(.top, .s)
      .padding(.bottom, .m)
      .motion(.windowReveal, value: problem)
      .onAppear { term = word.term }
      .onDisappear { store.rename(word.id, to: term) }
      .onChange(of: word.term) { term = word.term }
      .onChange(of: focus) { old, _ in if old == .term(word.id) { rename() } }
      .onExitCommand {
        term = word.term
        focus = .word(word.id)
      }
    }

    private var spellings: some View {
      WrappingRow(spacing: Space.xs.points) {
        ForEach(word.soundsLike, id: \.self) { spelling in
          HStack(spacing: Space.xs.points) {
            Text(spelling).textStyle(.callout)
            Button("Remove “\(spelling)”", systemImage: "xmark") {
              store.removeSpelling(spelling, from: word.id)
            }
            .labelStyle(.iconOnly)
            .imageScale(.small)
            .appButton(.quiet, size: .small)
          }
          .padding(.horizontal, .s)
          .padding(.vertical, .xxs)
          .background(.token(.selection), in: Capsule())
        }
      }
    }

    private var always: Binding<Bool> {
      Binding(get: { word.always }, set: { store.setAlways($0, for: word.id) })
    }

    private func rename() {
      switch store.rename(word.id, to: term) {
      case .done: problem = nil
      case .taken:
        problem = "“\(term)” is already in your words."
        term = word.term
      case nil: term = word.term
      }
    }

    private func addSpelling() {
      if store.addSpelling(spelling, to: word.id) {
        spelling = ""
        problem = nil
      } else if !spelling.isEmpty {
        problem = "A spelling needs at least three letters."
      }
      spellingFocused = true
    }
  }

  /// Views side by side that continue on the next line.
  private struct WrappingRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      place(subviews, in: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      for (subview, origin) in zip(subviews, place(subviews, in: bounds.width).origins) {
        subview.place(
          at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
          proposal: ProposedViewSize(width: bounds.width, height: nil))
      }
    }

    private func place(_ subviews: Subviews, in width: CGFloat) -> (origins: [CGPoint], size: CGSize) {
      var origins: [CGPoint] = []
      var next = CGPoint.zero
      var size = CGSize.zero
      var lineHeight: CGFloat = 0
      for subview in subviews {
        let fitting = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        if next.x > 0, next.x + fitting.width > width {
          next = CGPoint(x: 0, y: next.y + lineHeight + spacing)
          lineHeight = 0
        }
        origins.append(next)
        lineHeight = max(lineHeight, fitting.height)
        size = CGSize(width: max(size.width, next.x + fitting.width), height: next.y + lineHeight)
        next.x += fitting.width + spacing
      }
      return (origins, size)
    }
  }
#endif
