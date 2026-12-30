#if FEATURE_VOCABULARY
  import AppKit
  import DesignSystem
  import SwiftUI
  import Vocabulary

  enum VocabularyFocus: Hashable {
    case newWord
    case word(VocabularyStore.Word.ID)
    case term(VocabularyStore.Word.ID)
  }

  /// A field for a new word, and the words.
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
        .task(id: store.words) { await page.checkFixes() }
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
          .safeAreaInset(edge: .bottom, spacing: 0) { if !store.isSaved { unsaved } }
          .onChange(of: focus) { old, focus in
            if case .term = old { rename() }
            guard case .word(let id) = focus else { return }
            proxy.scrollTo(id)
          }
          .onChange(of: added) { _, id in withAnimation(unfold) { proxy.scrollTo(id) } }
          .onChange(of: page.openWord) { _, id in
            guard let id else { return }
            Task { await reveal(id, proxy) }
          }
        }
        .searchable(text: $page.query, prompt: "Find a word")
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

    /// The word first, because a lazy row has no place for its details before it is built.
    private func reveal(_ id: VocabularyStore.Word.ID, _ proxy: ScrollViewProxy) async {
      withAnimation(unfold) { proxy.scrollTo(id) }
      try? await Task.sleep(for: .milliseconds(50))
      withAnimation(unfold) { proxy.scrollTo(WordDetail.ID(word: id)) }
    }

    private var unfold: Animation? { Motion.windowUnfold.resolved(reduceMotion: reduceMotion) }

    private var header: some View {
      VStack(alignment: .leading, spacing: Space.m.points) {
        Text("Names and terms OpenVocally should spell your way.")
          .foregroundStyle(.secondary)
          .padding(.horizontal, Self.rowInset)
        TextField("Add a word", text: $page.newWord, prompt: Text("Add a word, such as Supabase"))
          .labelsHidden()
          .textFieldStyle(.plain)
          .focused($focus, equals: .newWord)
          .onKeyPress(.downArrow) {
            guard let first = page.word(after: nil) else { return .ignored }
            focus = .word(first)
            return .handled
          }
          .disabled(store.state != .ready)
          .accessibilityLabel("Add a word")
          // Taller than a system text field, because adding a word is what the page is for.
          .padding(.horizontal, Self.rowInset)
          .padding(.vertical, Self.rowInset)
          .contentShape(.rect)
          .onTapGesture { focus = .newWord }
          .background {
            Radius.small.shape
              .fill(.token(.contentBackground))
              .strokeBorder(.token(.separator))
          }
          .overlay {
            if focus == .newWord {
              Radius.small.shape
                .stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)  // allowed: focus ring
            }
          }
          .addsOnReturn(note: exists, action: add)
      }
      .padding(.horizontal, .xl)
      .padding(.top, .m)
      .padding(.bottom, .s)
      .task(id: page.note) {
        guard page.note != nil, (try? await Task.sleep(for: Self.noteTime)) != nil else { return }
        page.clearNote()
      }
    }

    /// A new word needs no note, because its row shows.
    private var exists: String? {
      if case .exists = page.note { page.note?.text } else { nil }
    }

    @ViewBuilder private var words: some View {
      let words = page.words
      if !words.isEmpty {
        let afterOpen = page.openWord.flatMap { page.word(after: $0) }
        // One row of the form for all words, because a form builds every row at once: 500 took two seconds.
        LazyVStack(spacing: 0) {
          ForEach(words) { word in
            VStack(spacing: 0) {
              if word.id != words.first?.id {
                Divider().opacity([page.openWord, afterOpen].contains(word.id) ? 0 : 1)
              }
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

    private func add() {
      withAnimation(unfold) { added = page.add() }
      focus = .newWord
      announce()
    }

    private func rename() {
      let renamed = page.openWord
      withAnimation(unfold) { page.rename() }
      guard let open = page.openWord, open != renamed else { return }
      focus = .word(open)
      announce()
    }

    private func announce() {
      if let note = page.note { AccessibilityNotification.Announcement(note.text).post() }
    }

    /// Deletes at once, because Undo brings the word back with its spellings.
    private func delete(_ id: VocabularyStore.Word.ID) {
      let next = page.word(after: id) ?? page.word(after: id, by: -1)
      guard let word = withAnimation(unfold, { page.delete(id) }) else { return }
      if focus == .word(id) || focus == .term(id) { focus = next.map(VocabularyFocus.word) ?? .newWord }
      undoManager?.registerUndo(withTarget: store) { $0.restore(word) }
      undoManager?.setActionName("Delete “\(word.term)”")
    }
  }

  extension VocabularyPage.Note {
    fileprivate var text: String {
      switch self {
      case .added(let term): "Added “\(term)”."
      case .exists(let term): "“\(term)” is already in your words."
      }
    }
  }

  extension View {
    /// A text field that adds what is typed when Return is pressed, or its sign is clicked. The note
    /// says what became of it, inside the field, so nothing below moves.
    func addsOnReturn(note: String? = nil, action: @escaping () -> Void) -> some View {
      onSubmit(action)
        .overlay(alignment: .trailing) {
          HStack(spacing: Space.s.points) {
            if let note {
              Text(note)
                .textStyle(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
            IconButton("Add", systemImage: "return", action: action)
              .imageScale(.small)
              .accessibilityHidden(true)
          }
          .padding(.trailing, .s)
        }
        .motion(.windowReveal, value: note)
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
#endif
