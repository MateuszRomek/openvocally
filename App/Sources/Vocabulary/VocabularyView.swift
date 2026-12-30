#if FEATURE_VOCABULARY
  import AppKit
  import DesignSystem
  import SwiftUI
  import Vocabulary

  /// Where the keyboard is on the Vocabulary page.
  enum VocabularyFocus: Hashable {
    case newWord
    case rightForm
    case word(VocabularyStore.Word.ID)
    case term(VocabularyStore.Word.ID)
  }

  /// The switch, a field for a new word, the last dictation to teach a word from, and the words.
  struct VocabularyView: View {
    @Bindable var page: VocabularyPage
    let history: History
    @FocusState private var focus: VocabularyFocus?
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let noteTime = Duration.seconds(5)

    private var store: VocabularyStore { page.store }

    var body: some View {
      content
        .navigationTitle("Vocabulary")
        .task { await store.load() }
        .task(id: history.database.map(ObjectIdentifier.init)) { await watchHistory() }
        .onDisappear(perform: page.close)
    }

    @ViewBuilder private var content: some View {
      if case .unreadable(let error) = store.state {
        UnreadableFile(store: store, error: error)
      } else {
        ScrollViewReader { proxy in
          Form {
            if !page.isSearching { top }
            wordsSection
          }
          .formStyle(.grouped)
          .safeAreaInset(edge: .bottom, spacing: 0) { if !store.isSaved { unsaved } }
          .onChange(of: focus) { _, focus in
            guard case .word(let id) = focus else { return }
            proxy.scrollTo(id)
          }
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

    @ViewBuilder private var top: some View {
      @Bindable var store = store
      Section {
        SettingRow("Use vocabulary", subtitle: "Writes your words your way in every dictation.") {
          Toggle("Use vocabulary", isOn: $store.isOn).labelsHidden().switchStyle()
        }
      }
      Section {
        HStack(spacing: Space.s.points) {
          TextField("Add a word", text: $page.newWord, prompt: Text("Add a word, then press Return"))
            .labelsHidden()
            .focused($focus, equals: .newWord)
            .onSubmit(add)
            .onKeyPress(.downArrow) {
              guard let first = page.word(after: nil) else { return .ignored }
              focus = .word(first)
              return .handled
            }
            .disabled(store.state != .ready)
          // Beside the field, so nothing below moves.
          if let note = page.note {
            Text(note.text).textStyle(.callout).foregroundStyle(.secondary).lineLimit(1).transition(.opacity)
          }
        }
        .motion(.windowReveal, value: page.note)
      }
      .task(id: page.note) {
        guard page.note != nil, (try? await Task.sleep(for: Self.noteTime)) != nil else { return }
        page.clearNote()
      }
      if store.isOn, let dictation = page.dictation {
        Section("Your last dictation") {
          LastDictationRow(page: page, dictation: dictation, focus: $focus)
        }
      }
    }

    private var wordsSection: some View {
      Section {
        if page.words.isEmpty {
          Text(
            page.isSearching
              ? "No word matches “\(page.query)”."
              : "No words yet. Add names and terms that come out wrong."
          )
          .foregroundStyle(.secondary)
        } else {
          // One row of the form for all words, because a form builds every row at once: 500 took two seconds.
          LazyVStack(spacing: 0) {
            ForEach(page.words) { word in
              VStack(spacing: 0) {
                if word.id != page.words.first?.id { Divider() }
                WordRow(page: page, word: word, focus: $focus, delete: { delete(word.id) })
              }
              .id(word.id)
            }
          }
          .padding(.vertical, -Space.s.points)
        }
      } header: {
        HStack(spacing: Space.s.points) {
          Text("Words")
          if !store.words.isEmpty {
            Text(page.words.count, format: .number).foregroundStyle(.secondary).monospacedDigit()
          }
        }
        .accessibilityElement(children: .combine)
      }
    }

    private func add() {
      withAnimation(unfold) { page.add() }
      focus = .newWord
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

    /// Follows the newest transcript, so a new dictation shows here and a deleted one goes.
    private func watchHistory() async {
      guard let database = history.database else {
        store.historyShows(nil)
        return
      }
      do {
        for try await page in database.transcripts(limit: 1) {
          guard let id = page.items.first?.id else {
            store.historyShows(nil)
            continue
          }
          store.historyShows(try await database.transcript(id: id)?.text)
        }
      } catch {
        store.historyShows(nil)
      }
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

  /// Shown in place of everything else, because a change would overwrite the file.
  private struct UnreadableFile: View {
    let store: VocabularyStore
    let error: VocabularyFile.ReadError

    var body: some View {
      ContentUnavailableView {
        Label("Your words can't be read", systemImage: "exclamationmark.triangle")
      } description: {
        Text(message)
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
