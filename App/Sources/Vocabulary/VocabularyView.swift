import AppKit
import DesignSystem
import SwiftUI
import Vocabulary

enum VocabularyFocus: Hashable {
  /// The field for a new word.
  case new
  /// One side of a row.
  case side(VocabularyPage.Edit)
  /// The field of the side that is being edited.
  case field(VocabularyPage.Edit)
  case delete(VocabularyStore.Word.ID)

  /// The word whose row has the keyboard.
  var word: VocabularyStore.Word.ID? {
    switch self {
    case .new: nil
    case .side(let place), .field(let place): place.word
    case .delete(let word): word
    }
  }
}

/// A field for a new word, and the words: what is heard on the left, what it becomes on the right.
struct VocabularyView: View {
  @Bindable var page: VocabularyPage
  @State private var added: VocabularyStore.Word.ID?
  /// Changes when the same word is added again too.
  @State private var additions = 0
  @FocusState private var focus: VocabularyFocus?
  @Environment(\.undoManager) private var undoManager
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// The space beside the form's card. The system caps the card's width and centers it, so the form says.
  @State private var margins = EdgeInsets(
    top: 0, leading: Space.xl.points, bottom: 0, trailing: Space.xl.points)
  @State private var hovers = RowHovers()

  private static let noteTime = Duration.seconds(5)
  private nonisolated static let space = "vocabulary"
  /// A grouped form adds more space above its card than there is between a field and its list.
  private static let cardTop = -Space.m.points

  private var store: VocabularyStore { page.store }

  var body: some View {
    content
      .navigationTitle("Vocabulary")
      .task { await store.load() }
      .onDisappear(perform: page.close)
  }

  @ViewBuilder private var content: some View {
    if case .unreadable(let error) = store.state {
      UnreadableFile(store: store, error: error)
    } else {
      ScrollViewReader { proxy in
        VStack(spacing: 0) {
          // Above the list, so a word can be added wherever the list is.
          header
          Form {
            // The footer is as wide as a row, and is there without one.
            Section {
              words
            } footer: {
              cardProbe
            }
          }
          .formStyle(.grouped)
          .scrollContentBackground(.hidden)
          .contentMargins(.top, Self.cardTop, for: .scrollContent)
        }
        .coordinateSpace(.named(Self.space))
        // A click beside a field ends the edit.
        .contentShape(.rect)
        .onTapGesture { focus = nil }
        .safeAreaInset(edge: .bottom, spacing: 0) { if !store.isSaved { unsaved } }
        .onChange(of: focus) { old, focus in
          if case .field(let place) = old, page.edit == place { withAnimation(unfold) { _ = page.endEdit() } }
          if let word = focus?.word { proxy.scrollTo(word) }
        }
        .onChange(of: additions) { withAnimation(unfold) { proxy.scrollTo(added) } }
      }
      .toolbar { search }
    }
  }

  /// The toolbar's own glass is as high as the sidebar button, too high beside the title, so the field
  /// brings glass of its own height.
  @ToolbarContentBuilder private var search: some ToolbarContent {
    if #available(macOS 26, *) {
      ToolbarItem(placement: .primaryAction) {
        searchField
          .surface(.control, in: .capsule)
          .padding(.trailing, .xs)
      }
      .sharedBackgroundVisibility(.hidden)
    } else {
      ToolbarItem(placement: .primaryAction) { searchField }
    }
  }

  private var searchField: some View {
    SearchField(text: $page.query, prompt: "Find a word").controlSize(.large)
  }

  /// Below the list, so it is in view wherever the change was made.
  private var unsaved: some View {
    Banner(
      tone: .attention, title: "Your last change isn't saved",
      message: "OpenVocally couldn't write the vocabulary file. The change works until you quit."
    ) {
      Button("Try Again", action: store.save).appButton(size: .small)
    }
    .padding(.horizontal, .l)
    .padding(.vertical, .m)
    .background(.bar)
  }

  private var unfold: Animation? { Motion.windowUnfold.resolved(reduceMotion: reduceMotion) }

  private var cardProbe: some View {
    Color.clear
      .frame(maxWidth: .infinity)
      .frame(height: 0)
      .onGeometryChange(for: EdgeInsets?.self) { proxy in
        proxy.bounds(of: .named(Self.space)).map {
          EdgeInsets(
            top: 0, leading: -$0.minX - RowMetrics.formInset, bottom: 0,
            trailing: $0.maxX - proxy.size.width - RowMetrics.formInset)
        }
      } action: {
        if let found = $0 { margins = found }
      }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: Space.m.points) {
      Text("Names and terms OpenVocally should spell your way.")
        .foregroundStyle(.secondary)
        .padding(.horizontal, RowMetrics.textInset)
      HStack(spacing: Space.s.points) {
        newWord
        if case .exists = page.note { existsNote }
        ReturnButton(action: add)
      }
      .motion(.windowReveal, value: page.note)
      .disabled(store.state != .ready)
      .padding(.horizontal, RowMetrics.textInset)
      // Taller than a system text field, because adding a word is what the page is for.
      .frame(height: RowMetrics.height)
      .contentShape(.rect)
      .onTapGesture { focus = .new }
      .fieldBox(Radius.card, isFocused: focus == .new)
      .reportsFrame(.newWord)
    }
    .padding(margins)
    .padding(.top, .m)
    .padding(.bottom, .s)
    .task(id: page.note) { if page.note != nil { await clearNotesLater() } }
    .task(id: closedRefusal) { if closedRefusal != nil { await clearNotesLater() } }
  }

  /// The note in a row after its field closed. A note beside an open field stays with it.
  private var closedRefusal: VocabularyStore.Refusal? { page.edit == nil ? page.refused?.refusal : nil }

  private func clearNotesLater() async {
    if (try? await Task.sleep(for: Self.noteTime)) != nil { page.clearNotes() }
  }

  private var newWord: some View {
    TextField("Your word", text: $page.newTerm, prompt: Text("Add a word, such as Supabase"))
      .labelsHidden()
      .textFieldStyle(.plain)
      // A note beside it can leave the prompt too little room.
      .truncationMode(.tail)
      .focused($focus, equals: .new)
      .onSubmit(add)
      .onKeyPress(.downArrow) {
        guard let first = page.word(after: nil) else { return .ignored }
        focus = .side(.init(word: first, side: .term))
        return .handled
      }
  }

  /// A new word needs no note, because its row shows.
  private var existsNote: some View {
    Text(page.note?.text ?? "")
      .textStyle(.callout)
      .foregroundStyle(.secondary)
      .lineLimit(1)
      .truncationMode(.middle)
      .layoutPriority(1)
      .allowsHitTesting(false)
      .transition(.opacity)
  }

  @ViewBuilder private var words: some View {
    let words = page.words
    if !words.isEmpty {
      // One row of the form for all words, because a form builds every row at once: 500 took two seconds.
      LazyVStack(spacing: 0) {
        ForEach(Array(zip(words, [nil] + words.map(\.id))), id: \.0.id) { word, previous in
          WordRow(
            page: page, word: word, previous: previous, hovers: hovers, focus: $focus,
            delete: { delete(word.id) }
          )
          .id(word.id)
        }
      }
      .padding(-RowMetrics.formInset)
    } else if page.isSearching {
      Text("No word matches “\(page.query)”.")
        .foregroundStyle(.secondary)
        .padding(.horizontal, RowMetrics.textInset - RowMetrics.formInset)
    }
  }

  /// Adds the word when one is typed. The keyboard stays for the next one.
  private func add() {
    focus = .new
    guard page.newTerm.contains(where: { !$0.isWhitespace }) else { return }
    withAnimation(unfold) {
      added = page.add()
      additions += 1
    }
    if let note = page.note { AccessibilityNotification.Announcement(note.text).post() }
  }

  /// Deletes at once, because Undo brings the word back with its spellings.
  private func delete(_ id: VocabularyStore.Word.ID) {
    let next = page.word(after: id) ?? page.word(after: id, by: -1)
    let hadFocus = focus?.word == id
    guard let word = withAnimation(unfold, { page.delete(id) }) else { return }
    // A rename in progress can have merged it into the next word, which is then the deleted one.
    if hadFocus {
      focus = (next == word.id ? nil : next).map { .side(.init(word: $0, side: .term)) } ?? .new
    }
    undoManager?.registerUndo(withTarget: store) { $0.restore(word) }
    undoManager?.setActionName("Delete “\(word.term)”")
  }
}

extension VocabularyPage.Note {
  fileprivate var text: String {
    switch self {
    case .added(let term): "Added “\(term)”."
    case .exists(let term): "“\(term)” is already in Vocabulary."
    }
  }
}

/// The sign at the end of a text field that Return adds what is typed. A click does the same.
struct ReturnButton: View {
  let action: () -> Void

  var body: some View {
    IconButton("Add", systemImage: "return", action: action)
      .imageScale(.small)
      .accessibilityHidden(true)
  }
}

/// Shown in place of everything else, because a change would overwrite the file.
private struct UnreadableFile: View {
  let store: VocabularyStore
  let error: VocabularyFile.ReadError

  /// The old file could not be renamed, so the user has to move it.
  private var isStuck: Bool { !store.isSaved }

  var body: some View {
    ContentUnavailableView {
      Label {
        Text("Can't open your vocabulary").foregroundStyle(.primary)
      } icon: {
        Image(systemName: "character.book.closed").foregroundStyle(.tertiary)
      }
    } description: {
      Text(message)
    } actions: {
      if isStuck {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) }
          .appButton(.primary)
      } else {
        Button("Start a New List") { Task { await store.startOver() } }.appButton(.primary)
      }
    }
    .task {
      // Back from Finder, where the file may have been moved or repaired.
      for await _ in NotificationCenter.default.notifications(
        named: NSApplication.didBecomeActiveNotification)
      { await store.load() }
    }
  }

  private var message: String {
    if isStuck { return "Move the old file out of its folder to start a new list." }
    return switch error {
    case .damaged: "The file is damaged. A new list keeps it as a backup."
    case .unknownVersion: "It's from a newer version of OpenVocally. Update the app, or start a new list."
    }
  }
}
