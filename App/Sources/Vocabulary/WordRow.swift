#if FEATURE_VOCABULARY
  import DesignSystem
  import SwiftUI
  import Vocabulary

  struct WordRow: View {
    @Bindable var page: VocabularyPage
    let word: VocabularyStore.Word
    @FocusState.Binding var focus: VocabularyFocus?
    let delete: () -> Void
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isOpen: Bool { page.openWord == word.id }
    private var isFocused: Bool { focus == .word(word.id) }

    var body: some View {
      VStack(alignment: .leading, spacing: 0) {
        line
        if isOpen {
          Divider()
          WordDetail(store: page.store, word: word)
            .id(WordDetail.ID(word: word.id))
        }
      }
      .padding(isOpen ? .horizontal : [], .s)
      .background {
        if isOpen {
          Radius.small.shape
            .fill(.token(.contentBackground))
            .strokeBorder(isFocused ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.token(.separator)))
        }
      }
      .padding(isOpen ? .horizontal : [], -Space.xs.points)
      .padding(isOpen ? .vertical : [], .xs)
      .onExitCommand(perform: close)
    }

    private var line: some View {
      HStack(spacing: Space.l.points) {
        if isOpen {
          termField
          Spacer(minLength: 0)
          Button("Delete", action: delete)
            .appButton(.quiet)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Delete “\(word.term)”")
        } else {
          Text(word.term).lineLimit(1).layoutPriority(1)
          Spacer(minLength: 0)
          if let fixes { Text(fixes).foregroundStyle(.secondary).lineLimit(1) }
        }
      }
      .allowsHitTesting(isOpen)
      .accessibilityHidden(!isOpen)
      .padding(.vertical, Space.s.points + Space.xxs.points)
      .background { target }
    }

    /// As wide as its text, so a click beside it closes the word.
    private var termField: some View {
      Text(page.typedTerm.isEmpty ? "Word" : page.typedTerm)
        .lineLimit(1)
        .padding(.trailing, .s)
        .hidden()
        .overlay {
          TextField("Word", text: $page.typedTerm)
            .labelsHidden()
            .textFieldStyle(.plain)
            .focused($focus, equals: .term(word.id))
            .onSubmit { focus = .word(word.id) }
        }
        .fontWeight(.semibold)
    }

    private var fixes: String? {
      let fixes = page.fixes(of: word)
      return fixes.isEmpty ? nil : "fixes " + fixes.map { "“\($0)”" }.joined(separator: ", ")
    }

    /// Takes the clicks and keys of the row. It lies behind the text, because a key typed in the
    /// term's field would also reach a view around that field.
    private var target: some View {
      Radius.small.shape
        .fill(!isOpen && (isFocused || isHovered) ? .token(.selection) : Color.clear)
        .padding(.horizontal, -Space.xs.points)
        .padding(.vertical, .xxs)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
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
        .contextMenu {
          Button(isOpen ? "Close" : "Edit", action: toggle)
          Divider()
          Button("Delete", role: .destructive, action: delete)
        }
        .accessibilityElement()
        .accessibilityLabel([word.term, fixes].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
        .accessibilityAction(.default, toggle)
        .accessibilityAction(named: "Delete", delete)
    }

    private func toggle() {
      withAnimation(Motion.windowUnfold.resolved(reduceMotion: reduceMotion)) {
        page.openWord = isOpen ? nil : word.id
      }
    }

    /// Escape in the term's field first puts the term back.
    private func close() {
      guard isOpen else { return }
      if focus == .term(word.id) {
        page.showTerm()
      } else {
        toggle()
      }
      focus = .word(word.id)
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
    @State private var spelling = ""
    @State private var isTooShort = false
    @State private var ordinary: [String] = []
    @FocusState private var spellingFocused: Bool

    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        Text("If it still comes out wrong, add what you got").textStyle(.callout).foregroundStyle(.secondary)
        if !word.soundsLike.isEmpty { spellings }
        TextField("Wrong spelling", text: $spelling, prompt: Text("Wrong spelling"))
          .labelsHidden()
          .textFieldStyle(.roundedBorder)
          .focused($spellingFocused)
          .addsOnReturn(action: addSpelling)
        if isTooShort {
          Label {
            Text("A wrong spelling needs at least three letters.")
              .textStyle(.callout)
              .foregroundStyle(.secondary)
          } icon: {
            StatusIcon(.attention)
          }
          .transition(.opacity)
        }
        if word.always || !ordinary.isEmpty {
          AlwaysReplace(term: word.term, ordinary: ordinary, isOn: always).padding(.top, .xs)
        }
      }
      .padding(.vertical, .m)
      .motion(.windowReveal, value: isTooShort)
      .motion(.windowReveal, value: ordinary)
      .task(id: word) {
        let ordinary = await store.ordinaryForms(of: word)
        if !Task.isCancelled { self.ordinary = ordinary }
      }
      .onChange(of: spelling) { isTooShort = false }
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

    private func addSpelling() {
      if store.addSpelling(spelling, to: word.id) {
        spelling = ""
      } else {
        isTooShort = !spelling.isEmpty
      }
      spellingFocused = true
    }
  }

  /// The switch for a word that is heard as an ordinary word too.
  struct AlwaysReplace: View {
    let term: String
    let ordinary: [String]
    @Binding var isOn: Bool

    var body: some View {
      SettingRow("Always replace", subtitle: explained) {
        Toggle("Always replace", isOn: $isOn).labelsHidden().switchStyle()
      }
      .transition(.opacity)
    }

    private var explained: String {
      let named = ordinary.prefix(2).map { "“\($0)”" }.joined(separator: " and ")
      guard isOn else {
        return ordinary.count == 1
          ? "\(named) is also an ordinary word, so OpenVocally leaves it alone."
          : "\(named) are also ordinary words, so OpenVocally leaves them alone."
      }
      return ordinary.isEmpty
        ? "Writes “\(term)” even when you mean an ordinary word."
        : "Turns \(named) into “\(term)” even when you mean the ordinary word."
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
