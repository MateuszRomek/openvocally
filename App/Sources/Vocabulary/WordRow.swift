import DesignSystem
import SwiftUI
import Vocabulary

/// The wrong spellings of a word, an arrow and the word. A click on either side edits it in place.
struct WordRow: View {
  @Bindable var page: VocabularyPage
  let word: VocabularyStore.Word
  @FocusState.Binding var focus: VocabularyFocus?
  let delete: () -> Void
  @State private var isHovered = false

  var body: some View {
    ArrowColumns {
      side(.wrongSpellings)
      ArrowColumns.arrow.opacity(hasArrow ? 1 : 0)
      HStack(spacing: Space.m.points) {
        side(.term)
        if let refusal { RefusalNote(refusal: refusal) }
        IconButton("Delete “\(word.term)”", systemImage: "trash", action: delete)
          .focused($focus, equals: .delete(word.id))
          .opacity(isActive ? 1 : 0)
      }
      .motion(.windowReveal, value: refusal)
    }
    .background {
      Radius.small.shape
        .fill(isActive ? .token(.selection) : Color.clear)
        .padding(.horizontal, -Space.s.points)
        .padding(.vertical, .xxs)
    }
    .contentShape(.rect)
    .onHover { isHovered = $0 }
    .contextMenu {
      Button("Edit Word") { edit(.term) }
      Button("Edit Wrong Spellings") { edit(.wrongSpellings) }
      Divider()
      Button("Delete", role: .destructive, action: delete)
    }
  }

  private var isActive: Bool { isHovered || focus?.word == word.id }

  /// Shows where a wrong spelling goes, also in the row of a new word.
  private var showsAdd: Bool { isActive || page.lastAdded == word.id }

  private var hasArrow: Bool { showsAdd || !word.wrongSpellings.isEmpty }

  private var refusal: VocabularyStore.Refusal? {
    page.refused.flatMap { $0.word == word.id ? $0.refusal : nil }
  }

  private var spellings: String { word.wrongSpellings.joined(separator: ", ") }

  private func edit(_ side: VocabularyPage.Side) { page.begin(.init(word: word.id, side: side)) }

  /// The text stays below its field, because the keyboard can only return to a view that is there.
  private func side(_ side: VocabularyPage.Side) -> some View {
    let place = VocabularyPage.Edit(word: word.id, side: side)
    let isEditing = page.edit == place
    return SideText(
      text: side == .term ? word.term : spellings, isTerm: side == .term, showsAdd: showsAdd,
      isFocused: focus == .side(place)
    )
    .contentShape(.rect)
    .onTapGesture { edit(side) }
    .focusable()
    .focusEffectDisabled()
    .focused($focus, equals: .side(place))
    .onKeyPress(keys: [.return, .space]) { _ in
      edit(side)
      return .handled
    }
    .onMoveCommand { move($0, from: side) }
    .onDeleteCommand(perform: delete)
    .accessibilityElement()
    .accessibilityLabel(label(of: side))
    .accessibilityHint(side == .term ? "Edits the word" : "Edits the wrong spellings")
    .accessibilityAddTraits(.isButton)
    .accessibilityAction(.default) { edit(side) }
    .accessibilityAction(named: "Delete", delete)
    .accessibilityHidden(isEditing)
    .opacity(isEditing ? 0 : 1)
    .overlay {
      if isEditing { SideField(page: page, place: place, term: word.term, focus: $focus) }
    }
  }

  private func label(of side: VocabularyPage.Side) -> String {
    switch side {
    case .term: word.term
    case .wrongSpellings where spellings.isEmpty: "Add a wrong spelling of \(word.term)"
    case .wrongSpellings: "\(spellings) becomes \(word.term)"
    }
  }

  private func move(_ direction: MoveCommandDirection, from side: VocabularyPage.Side) {
    func go(to id: VocabularyStore.Word.ID, _ side: VocabularyPage.Side) {
      focus = .side(.init(word: id, side: side))
    }
    switch direction {
    case .up:
      if let previous = page.word(after: word.id, by: -1) {
        go(to: previous, side)
      } else {
        focus = .new
      }
    case .down: if let next = page.word(after: word.id) { go(to: next, side) }
    case .left: go(to: word.id, .wrongSpellings)
    case .right: go(to: word.id, .term)
    @unknown default: break
    }
  }
}

extension View {
  /// The height of a row, whether its side is a text or a field.
  fileprivate func sidePadding() -> some View { padding(.vertical, Space.s.points + Space.xxs.points) }

  /// A box around a side that leaves its text where it was.
  fileprivate func sideBox(isEditing: Bool, isFocused: Bool) -> some View {
    background {
      if isEditing || isFocused {
        Radius.small.shape
          .fill(isEditing ? .token(.contentBackground) : Color.clear)
          .stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)  // allowed: focus ring
          .padding(.horizontal, -Space.s.points)
          .padding(.vertical, .xs)
      }
    }
  }
}

private struct SideText: View {
  let text: String
  let isTerm: Bool
  let showsAdd: Bool
  let isFocused: Bool

  var body: some View {
    ViewThatFits(in: .horizontal) {
      Text(text.isEmpty ? "Add" : text)
      Text(text).truncationMode(.tail).help(text)
    }
    .opacity(text.isEmpty && !showsAdd ? 0 : 1)
    .lineLimit(1)
    .foregroundStyle(isTerm ? .primary : .secondary)
    .frame(maxWidth: .infinity, alignment: .leading)
    .sidePadding()
    .sideBox(isEditing: false, isFocused: isFocused)
  }
}

private struct SideField: View {
  @Bindable var page: VocabularyPage
  let place: VocabularyPage.Edit
  let term: String
  @FocusState.Binding var focus: VocabularyFocus?
  @State private var selection: TextSelection?

  private var isTerm: Bool { place.side == .term }

  var body: some View {
    TextField(
      isTerm ? "Word" : "Wrong spellings of \(term), with commas between them", text: $page.typed,
      selection: $selection,
      prompt: Text(isTerm ? "Your word" : "Wrong spelling, another one")
    )
    .labelsHidden()
    .textFieldStyle(.plain)
    .focused($focus, equals: .field(place))
    .onSubmit(submit)
    .onExitCommand {
      page.cancelEdit()
      focus = .side(place)
    }
    .onAppear { focus = .field(place) }
    .onChange(of: focus) { _, focus in
      // The next wrong spelling goes after the others. A term is selected, as in a rename in Finder.
      if focus == .field(place), !isTerm { selection = TextSelection(insertionPoint: page.typed.endIndex) }
    }
    .sidePadding()
    .sideBox(isEditing: true, isFocused: true)
  }

  private func submit() {
    if let word = page.submit() {
      focus = .side(.init(word: word, side: place.side))
    } else {
      focus = .field(place)
      if let refusal = page.refused?.refusal {
        AccessibilityNotification.Announcement(refusal.text).post()
      }
    }
  }
}

/// Says beside a field why a wrong spelling was not taken.
private struct RefusalNote: View {
  let refusal: VocabularyStore.Refusal

  var body: some View {
    HStack(spacing: Space.xs.points) {
      StatusIcon(.attention)
      Text(refusal.text).lineLimit(1).truncationMode(.middle)
    }
    .textStyle(.callout)
    .foregroundStyle(.secondary)
    .layoutPriority(1)
    .allowsHitTesting(false)
    .transition(.opacity)
  }
}

extension VocabularyStore.Refusal {
  var text: String {
    switch self {
    case .tooShort(let spelling): "“\(spelling)” needs 3 letters."
    case .tooLong: "Use up to 4 words."
    case .hasSymbols: "Use words without symbols."
    case .isWord(let term): "“\(term)” is already in Vocabulary."
    }
  }
}

/// The wrong spellings, an arrow and the word, at the same places in every row.
private struct ArrowColumns: Layout {
  private static let share = 0.4

  static var arrow: some View {
    Image(systemName: "arrow.right")
      .imageScale(.small)
      .foregroundStyle(.secondary)
      .accessibilityHidden(true)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.replacingUnspecifiedDimensions().width
    let height = zip(subviews, columns(in: width, subviews)).map { subview, column in
      subview.sizeThatFits(ProposedViewSize(width: column.width, height: nil)).height
    }
    return CGSize(width: width, height: height.max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (subview, column) in zip(subviews, columns(in: bounds.width, subviews)) {
      subview.place(
        at: CGPoint(x: bounds.minX + column.x, y: bounds.midY), anchor: .leading,
        proposal: ProposedViewSize(width: column.width, height: nil))
    }
  }

  private func columns(in width: CGFloat, _ subviews: Subviews) -> [(x: CGFloat, width: CGFloat)] {
    guard subviews.count == 3 else { return [] }
    let gap = Space.l.points
    let left = width * Self.share
    let arrow = subviews[1].sizeThatFits(.unspecified).width
    let right = left + arrow + 2 * gap
    return [(0, left), (left + gap, arrow), (right, max(0, width - right))]
  }
}
