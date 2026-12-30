#if FEATURE_VOCABULARY
  import AppKit
  import DesignSystem
  import SwiftUI
  import Vocabulary

  /// The popover at misheard words in a transcript. It first shows one button and leaves the keyboard
  /// with the text, and a click turns it into a field for the right form.
  @MainActor final class FixPopover: NSObject, NSPopoverDelegate {
    /// A new one each time, because one that is closing can't show again.
    private var popover: NSPopover?
    /// Set while the field shows.
    private var editedFix: VocabularyFix?

    var isShown: Bool { popover != nil }

    /// What the field is for, once something is typed in it.
    var typedFix: VocabularyFix? { isShown && editedFix?.isUnchanged == false ? editedFix : nil }

    func offer(_ fix: VocabularyFix, at place: NSRect, in view: NSView) {
      editedFix = nil
      show(
        Button("Fix") { [weak self, weak view] in
          if let view { self?.edit(fix, at: place, in: view) }
        }
        .appButton(.quiet)
        .foregroundStyle(.primary)
        .focusable(false)
        .padding(.horizontal, .s)
        .padding(.vertical, .xs),
        at: place, in: view)
    }

    func edit(_ fix: VocabularyFix, at place: NSRect, in view: NSView) {
      editedFix = fix
      show(FixForm(fix: fix, close: { [weak self] in self?.close() }), at: place, in: view)
      popover?.contentViewController?.view.window?.makeKey()
    }

    func close() {
      popover?.animates = false
      popover?.close()
      popover = nil
    }

    func closeOffer() {
      if editedFix == nil { close() }
    }

    func move(to place: NSRect) { popover?.positioningRect = place }

    func popoverWillClose(_ notification: Notification) {
      if notification.object as? NSPopover === popover { popover = nil }
    }

    private func show(_ content: some View, at place: NSRect, in view: NSView) {
      let host = NSHostingController(rootView: content)
      host.sizingOptions = .preferredContentSize
      let shown = popover
      let popover = shown ?? NSPopover()
      self.popover = popover
      popover.delegate = self
      // The text closes the button itself. A click elsewhere closes the field.
      popover.behavior = editedFix == nil ? .applicationDefined : .transient
      popover.contentViewController = host
      if shown == nil {
        // Below, so it leaves the header above the text free. It goes above when there is no room.
        popover.show(relativeTo: place, of: view, preferredEdge: .maxY)
      } else {
        popover.positioningRect = place
      }
    }
  }

  private struct FixForm: View {
    @Bindable var fix: VocabularyFix
    let close: () -> Void
    @FocusState private var isFocused: Bool

    private static let width: CGFloat = 260

    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        TextField("Right spelling of \(fix.heard)", text: $fix.right)
          .labelsHidden()
          .textFieldStyle(.roundedBorder)
          .focused($isFocused)
          .addsOnReturn(action: save)
        if let owner = fix.owner {
          Text("“\(owner)” is already in Vocabulary.")
            .textStyle(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
        }
        if fix.isOrdinary {
          // Not a switch: nothing happens until Return.
          Toggle(isOn: $fix.always) {
            Text("Always change “\(fix.heard)”").lineLimit(1).truncationMode(.middle)
          }
          .toggleStyle(.checkbox)
          .transition(.opacity)
        }
      }
      .motion(.windowReveal, value: fix.isOrdinary)
      .padding(.m)
      .frame(width: Self.width)
      .onAppear { isFocused = true }
      .onExitCommand(perform: close)
      .task(id: fix.right) { await fix.check() }
    }

    private func save() {
      guard !fix.isUnchanged else {
        close()
        return
      }
      Task {
        guard let term = await fix.save() else { return }
        close()
        AccessibilityNotification.Announcement("Added “\(term)” to Vocabulary.").post()
      }
    }
  }
#endif
