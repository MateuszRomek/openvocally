import DesignSystem
import SwiftUI
import Vocabulary

/// The list and the field above it share these, so their text and edges line up.
enum RowMetrics {
  static let height: CGFloat = 44
  /// From the edge of the card to the text and the dividers.
  static let textInset: CGFloat = 14
  /// From the edge of the row to its wash and its fields.
  static let washInset = Space.xs.points
  /// Where a grouped form puts the content of its rows, inside the card.
  static let formInset: CGFloat = 10
}

/// What `VocabularyHarness` measures.
enum VocabularyPart: Hashable {
  /// The field above the list.
  case newWord
  case row(VocabularyStore.Word.ID)
  case wash(VocabularyStore.Word.ID)
  /// The line above a row.
  case divider(VocabularyStore.Word.ID)
  /// The box of a side.
  case side(VocabularyPage.Side, VocabularyStore.Word.ID)
}

/// Where the pointer is. Each row has an object of its own, so a move redraws only the rows beside it.
@MainActor final class RowHovers {
  @MainActor @Observable final class Row { var isHovered = false }

  private var rows: [VocabularyStore.Word.ID: Row] = [:]

  subscript(word: VocabularyStore.Word.ID) -> Row {
    if let row = rows[word] { return row }
    let row = Row()
    rows[word] = row
    return row
  }
}

/// The wrong spellings of a word, an arrow and the word. A click on either side edits it in place.
struct WordRow: View {
  @Bindable var page: VocabularyPage
  let word: VocabularyStore.Word
  let previous: VocabularyStore.Word.ID?
  let hovers: RowHovers
  @FocusState.Binding var focus: VocabularyFocus?
  let delete: () -> Void

  var body: some View {
    ArrowColumns {
      side(.wrongSpellings)
        .fieldBox(Radius.row, isField: isEditing, isFocused: hasRing(.wrongSpellings))
        .reportsFrame(.side(.wrongSpellings, word.id))
      ArrowColumns.arrow.opacity(hasArrow ? 1 : 0)
      HStack(spacing: Space.m.points) {
        side(.term)
        if let refusal { RefusalNote(refusal: refusal) }
        IconButton("Delete “\(word.term)”", systemImage: "trash", action: delete)
          .focused($focus, equals: .delete(word.id))
          .opacity(isActive ? 1 : 0)
      }
      .motion(.windowReveal, value: refusal)
      .padding(.trailing, RowMetrics.textInset - RowMetrics.washInset)
      .fieldBox(Radius.row, isField: isEditing, isFocused: hasRing(.term))
      .reportsFrame(.side(.term, word.id))
    }
    .padding(RowMetrics.washInset)
    .frame(height: RowMetrics.height)
    .background {
      if isActive, !isEditing {
        Radius.row.shape
          .fill(.token(.selection))
          .reportsFrame(.wash(word.id))
          .padding(RowMetrics.washInset)
      }
    }
    .overlay(alignment: .top) {
      // The wash stands alone, without a line above or below it.
      if let previous, !isActive, !isActive(previous) {
        Divider().reportsFrame(.divider(word.id)).padding(.horizontal, RowMetrics.textInset)
      }
    }
    .reportsFrame(.row(word.id))
    .contentShape(.rect)
    .onHover { hovers[word.id].isHovered = $0 }
    // Undo brings back a word with the same id, and the pointer may be elsewhere by then.
    .onDisappear { hovers[word.id].isHovered = false }
    .contextMenu {
      Button("Edit Word") { edit(.term) }
      Button("Edit Wrong Spellings") { edit(.wrongSpellings) }
      Divider()
      Button("Delete", role: .destructive, action: delete)
    }
  }

  private var isActive: Bool { isActive(word.id) }

  private func isActive(_ word: VocabularyStore.Word.ID) -> Bool {
    hovers[word].isHovered || focus?.word == word || page.edit?.word == word
  }

  private var isEditing: Bool { page.edit?.word == word.id }

  private func hasRing(_ side: VocabularyPage.Side) -> Bool {
    let place = VocabularyPage.Edit(word: word.id, side: side)
    return page.edit == place || focus == .side(place)
  }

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
      text: side == .term ? word.term : spellings, isTerm: side == .term, showsAdd: showsAdd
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
  /// The box of a text field, with the focus ring inside its edge so that it keeps its distance from the
  /// card's. Without `isField` only the ring shows.
  func fieldBox(_ radius: Radius, isField: Bool = true, isFocused: Bool) -> some View {
    background {
      if isField { radius.shape.fill(.token(.contentBackground)).strokeBorder(.token(.separator)) }
      if isFocused {
        radius.shape
          .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)  // allowed: focus ring
      }
    }
  }

  @ViewBuilder func reportsFrame(_ part: VocabularyPart) -> some View {
    #if DEBUG
      onGeometryChange(for: CGRect.self) {
        $0.frame(in: .global)
      } action: {
        VocabularyHarness.frames[part] = $0
      }
      .onDisappear { VocabularyHarness.frames[part] = nil }
    #else
      self
    #endif
  }

  /// Fills its side's box, with the text where the field above the list has it.
  fileprivate func sideText() -> some View {
    padding(.horizontal, RowMetrics.textInset - RowMetrics.washInset)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }
}

private struct SideText: View {
  let text: String
  let isTerm: Bool
  let showsAdd: Bool

  var body: some View {
    ViewThatFits(in: .horizontal) {
      Text(text.isEmpty ? "Add" : text)
      Text(text).truncationMode(.tail).help(text)
    }
    .opacity(text.isEmpty && !showsAdd ? 0 : 1)
    .lineLimit(1)
    .foregroundStyle(isTerm ? .primary : .secondary)
    .sideText()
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
    .sideText()
    .contentShape(.rect)
    .onTapGesture { focus = .field(place) }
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
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (subview, column) in zip(subviews, columns(in: bounds.width, subviews)) {
      subview.place(
        at: CGPoint(x: bounds.minX + column.x, y: bounds.midY), anchor: .leading,
        proposal: ProposedViewSize(width: column.width, height: bounds.height))
    }
  }

  private func columns(in width: CGFloat, _ subviews: Subviews) -> [(x: CGFloat, width: CGFloat)] {
    guard subviews.count == 3 else { return [] }
    let gap = Space.m.points
    let left = width * Self.share
    let arrow = subviews[1].sizeThatFits(.unspecified).width
    let right = left + arrow + 2 * gap
    return [(0, left), (left + gap, arrow), (right, max(0, width - right))]
  }
}
