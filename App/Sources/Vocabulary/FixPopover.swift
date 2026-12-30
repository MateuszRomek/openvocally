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
    private var isEditing = false

    var isShown: Bool { popover != nil }

    func offer(_ fix: VocabularyFix, at place: NSRect, in view: NSView) {
      isEditing = false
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
      isEditing = true
      show(FixForm(fix: fix, close: { [weak self] in self?.close() }), at: place, in: view)
      popover?.contentViewController?.view.window?.makeKey()
    }

    func close() {
      popover?.close()
      popover = nil
    }

    func closeOffer() {
      if !isEditing { close() }
    }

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
      popover.behavior = isEditing ? .transient : .applicationDefined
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
        Text("“\(fix.heard)” should be").foregroundStyle(.secondary).lineLimit(1)
        TextField("Right spelling", text: $fix.right, prompt: Text("Right spelling"))
          .labelsHidden()
          .textFieldStyle(.roundedBorder)
          .focused($isFocused)
          .addsOnReturn(action: save)
        if let owner = fix.owner {
          Label {
            Text("“\(fix.heard)” already belongs to “\(owner)” in Vocabulary.")
              .textStyle(.callout)
              .foregroundStyle(.secondary)
          } icon: {
            StatusIcon(.attention)
          }
        }
        if let term = fix.ordinaryFor {
          AlwaysReplace(term: term, ordinary: [fix.heard], isOn: $fix.always).padding(.top, .xs)
        }
      }
      .padding(.m)
      .frame(width: Self.width)
      .onAppear { isFocused = true }
      .onExitCommand(perform: close)
      .task(id: fix.right) { await fix.check() }
    }

    private func save() {
      Task {
        guard let term = await fix.save() else { return }
        close()
        AccessibilityNotification.Announcement("Added “\(term)” to Vocabulary.").post()
      }
    }
  }
#endif
