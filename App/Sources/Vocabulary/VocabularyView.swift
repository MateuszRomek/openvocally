import AppKit
import DesignSystem
import SwiftUI
import Vocabulary

enum VocabularyFocus: Hashable {
  /// A field for a new word.
  case new(VocabularyPage.Side)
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

/// Fields for a new word, and the words: what is heard on the left, what it becomes on the right.
struct VocabularyView: View {
  @Bindable var page: VocabularyPage
  @State private var added: VocabularyStore.Word.ID?
  @FocusState private var focus: VocabularyFocus?
  @Environment(\.undoManager) private var undoManager
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private static let noteTime = Duration.seconds(5)
  /// Where a grouped form starts the text of its rows.
  private static let rowInset: CGFloat = 10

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
          Form { Section { words } }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 0, for: .scrollContent)
        }
        // A click beside a field ends the edit.
        .contentShape(.rect)
        .onTapGesture { focus = nil }
        .safeAreaInset(edge: .bottom, spacing: 0) { if !store.isSaved { unsaved } }
        .onChange(of: focus) { old, focus in
          if case .field(let place) = old, page.edit == place { withAnimation(unfold) { _ = page.endEdit() } }
          if let word = focus?.word { proxy.scrollTo(word) }
        }
        .onChange(of: added) { _, id in withAnimation(unfold) { proxy.scrollTo(id) } }
      }
      .toolbar {
        ToolbarItem(placement: .primaryAction) { SearchField(text: $page.query, prompt: "Find a word") }
      }
    }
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

  private var header: some View {
    VStack(alignment: .leading, spacing: Space.m.points) {
      Text("Names and terms OpenVocally should spell your way.")
        .foregroundStyle(.secondary)
        .padding(.horizontal, Self.rowInset)
      ArrowColumns {
        newField(.spellings, "Wrong spelling", $page.newSpellings)
        ArrowColumns.arrow
        HStack(spacing: Space.s.points) {
          newField(.term, "Your word", $page.newTerm)
          note
          ReturnButton(action: add)
        }
        .motion(.windowReveal, value: page.note)
      }
      .disabled(store.state != .ready)
      .padding(.horizontal, Self.rowInset)
      .background {
        Radius.small.shape
          .fill(.token(.contentBackground))
          .strokeBorder(.token(.separator))
      }
      .overlay {
        if case .new = focus {
          Radius.small.shape
            .stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)  // allowed: focus ring
            .allowsHitTesting(false)
        }
      }
    }
    .padding(.horizontal, .xl)
    .padding(.top, .m)
    .padding(.bottom, .s)
    .task(id: page.passingNote) {
      guard page.passingNote != nil, (try? await Task.sleep(for: Self.noteTime)) != nil else { return }
      page.clearNotes()
    }
  }

  private func newField(
    _ side: VocabularyPage.Side, _ title: String, _ text: Binding<String>
  ) -> some View {
    TextField(title, text: text, prompt: Text(title))
      .labelsHidden()
      .textFieldStyle(.plain)
      .focused($focus, equals: .new(side))
      .onSubmit(add)
      .onKeyPress(.downArrow) {
        guard let first = page.word(after: nil) else { return .ignored }
        focus = .side(.init(word: first, side: side))
        return .handled
      }
      .onChange(of: text.wrappedValue) { _, typed in if !typed.isEmpty { page.clearNotes() } }
      // Taller than a system text field, because adding a word is what the page is for.
      .padding(.vertical, Self.rowInset)
      .contentShape(.rect)
      .onTapGesture { focus = .new(side) }
  }

  /// A new word needs no note, because its row shows.
  @ViewBuilder private var note: some View {
    switch page.note {
    case .refused(let refusal): RefusalNote(refusal: refusal)
    case .exists:
      Text(page.note?.text ?? "")
        .textStyle(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.middle)
        .layoutPriority(1)
        .allowsHitTesting(false)
        .transition(.opacity)
    case .added, nil: EmptyView()
    }
  }

  @ViewBuilder private var words: some View {
    let words = page.words
    if !words.isEmpty {
      // One row of the form for all words, because a form builds every row at once: 500 took two seconds.
      LazyVStack(spacing: 0) {
        ForEach(words) { word in
          VStack(spacing: 0) {
            if word.id != words.first?.id { Divider() }
            WordRow(page: page, word: word, focus: $focus, delete: { delete(word.id) })
          }
          .id(word.id)
        }
      }
      .padding(.vertical, -Space.s.points)
    } else if page.isSearching {
      Text("No word matches “\(page.query)”.").foregroundStyle(.secondary)
    }
  }

  /// Adds the word when one is typed. The keyboard is then where the next one starts.
  private func add() {
    guard page.newTerm.contains(where: { !$0.isWhitespace }) else {
      focus = .new(.term)
      return
    }
    withAnimation(unfold) { added = page.add() }
    focus = .new(.spellings)
    if let note = page.note { AccessibilityNotification.Announcement(note.text).post() }
  }

  /// Deletes at once, because Undo brings the word back with its spellings.
  private func delete(_ id: VocabularyStore.Word.ID) {
    let next = page.word(after: id) ?? page.word(after: id, by: -1)
    let hadFocus = focus?.word == id
    guard let word = withAnimation(unfold, { page.delete(id) }) else { return }
    if hadFocus { focus = next.map { .side(.init(word: $0, side: .term)) } ?? .new(.spellings) }
    undoManager?.registerUndo(withTarget: store) { $0.restore(word) }
    undoManager?.setActionName("Delete “\(word.term)”")
  }
}

extension VocabularyPage.Note {
  fileprivate var text: String {
    switch self {
    case .added(let term): "Added “\(term)”."
    case .exists(let term): "“\(term)” is already in Vocabulary."
    case .refused(let refusal): refusal.text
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

  var body: some View {
    ContentUnavailableView {
      Label("Your words can't be read", systemImage: "exclamationmark.triangle")
    } description: {
      Text(message)
      if !store.isSaved {
        Text(
          "OpenVocally couldn't rename the old file. Move it out of its folder in Finder, then try again.")
      }
    } actions: {
      Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) }
        .appButton()
      Button("Start a New List") { Task { await store.startOver() } }.appButton()
    }
  }

  private var message: String {
    let reason =
      switch error {
      case .damaged: "The vocabulary file is damaged."
      case .unknownVersion: "A newer version of OpenVocally wrote the vocabulary file."
      }
    return "\(reason) Dictation works without it. If you start a new list, OpenVocally keeps the old file."
  }
}
