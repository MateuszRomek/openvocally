#if FEATURE_VOCABULARY
  import AppKit
  import DesignSystem
  import SwiftUI
  import Vocabulary

  /// The transcript as a `Text` shows it, in a native text view, because a `Text` does not say what is
  /// selected. A few selected words get a small popover that adds them to the vocabulary.
  struct FixableText: NSViewRepresentable {
    let text: String
    let vocabulary: VocabularyStore

    func makeNSView(context: Context) -> FixableTextView {
      FixableTextView.make(text, vocabulary: vocabulary)
    }

    func updateNSView(_ view: FixableTextView, context: Context) {
      if view.string != text { view.show(text) }
    }

    static func dismantleNSView(_ view: FixableTextView, coordinator: ()) {
      view.fixing.close()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: FixableTextView, context: Context) -> CGSize? {
      guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
      return CGSize(width: width, height: nsView.height(in: width))
    }
  }

  final class FixableTextView: NSTextView {
    let fixing = FixPopover()
    private var vocabulary: VocabularyStore?
    private var isTracking = false
    private var heights: [CGFloat: CGFloat] = [:]
    private var scrolling: (any NSObjectProtocol)?

    static func make(_ text: String, vocabulary: VocabularyStore) -> FixableTextView {
      let view = FixableTextView(usingTextLayoutManager: false)
      view.vocabulary = vocabulary
      view.isEditable = false
      view.drawsBackground = false
      view.textContainerInset = .zero
      view.textContainer?.lineFragmentPadding = 0
      view.isVerticallyResizable = false
      // What a selectable `Text` uses.
      view.selectedTextAttributes = [.backgroundColor: NSColor.controlAccentColor]
      view.show(text)
      return view
    }

    func show(_ text: String) {
      fixing.close()
      heights = [:]
      let paragraph = NSMutableParagraphStyle()
      paragraph.lineSpacing = LineSpacing.reading.points
      textStorage?.setAttributedString(
        NSAttributedString(
          string: text,
          attributes: [
            // A `Text` is opaque here, unlike `labelColor`.
            .font: NSFont.preferredFont(forTextStyle: .body), .foregroundColor: NSColor.textColor,
            .paragraphStyle: paragraph,
          ]))
    }

    /// Keeps the lines for the view, which mostly gets this width next.
    func height(in width: CGFloat) -> CGFloat {
      if let height = heights[width] { return height }
      guard let textContainer, let layoutManager else { return 0 }
      textContainer.size.width = width
      layoutManager.ensureLayout(for: textContainer)
      let height = ceil(layoutManager.usedRect(for: textContainer).height)
      heights[width] = height
      needsLayout = true
      return height
    }

    /// SwiftUI also asks about widths that the view never gets.
    override func layout() {
      super.layout()
      if let textContainer, textContainer.size.width != bounds.width {
        textContainer.size.width = bounds.width
      }
    }

    /// As VoiceOver reads a `Text`, not "text entry area".
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }

    // MARK: Fixing

    private var selectedFix: VocabularyFix? {
      vocabulary.flatMap { VocabularyFix(selectedRange(), in: string, for: $0) }
    }

    private func offerFix() {
      guard let fix = selectedFix else {
        fixing.close()
        return
      }
      fixing.offer(fix, at: place(of: fix), in: self)
    }

    private func place(of fix: VocabularyFix) -> NSRect {
      let onScreen = firstRect(forCharacterRange: fix.range, actualRange: nil)
      return convert(window?.convertFromScreen(onScreen) ?? .zero, from: nil)
    }

    override func setSelectedRanges(
      _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
      super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
      if !stillSelecting, !isTracking { offerFix() }
    }

    override func mouseDown(with event: NSEvent) {
      fixing.close()
      isTracking = true
      super.mouseDown(with: event)
      isTracking = false
      offerFix()
    }

    /// A right click selects the word under it, and the menu has the same action.
    override func menu(for event: NSEvent) -> NSMenu? {
      fixing.close()
      isTracking = true
      defer { isTracking = false }
      let menu = super.menu(for: event)
      guard let menu, selectedFix != nil else { return menu }
      let item = NSMenuItem(title: "Fix…", action: #selector(fixSelection), keyEquivalent: "")
      item.target = self
      menu.insertItem(item, at: 0)
      menu.insertItem(.separator(), at: 1)
      return menu
    }

    @objc private func fixSelection() {
      guard let fix = selectedFix else { return }
      fixing.edit(fix, at: place(of: fix), in: self)
    }

    /// Not `cancelOperation`, which no superclass has: Escape without a popover must go on to the window.
    override func doCommand(by selector: Selector) {
      if selector == #selector(NSResponder.cancelOperation(_:)), fixing.isShown {
        fixing.close()
      } else {
        super.doCommand(by: selector)
      }
    }

    /// The words are now in another place, or out of sight.
    private func textMoved() {
      guard let fix = fixing.typedFix else {
        fixing.close()
        return
      }
      let place = place(of: fix)
      if visibleRect.contains(place) { fixing.move(to: place) } else { fixing.close() }
    }

    override func setFrameSize(_ size: NSSize) {
      let width = frame.width
      super.setFrameSize(size)
      if frame.width != width { textMoved() }
    }

    override func resignFirstResponder() -> Bool {
      let resigns = super.resignFirstResponder()
      if resigns { fixing.closeOffer() }
      return resigns
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      scrolling.map(NotificationCenter.default.removeObserver)
      scrolling = nil
      guard window != nil, let clip = enclosingScrollView?.contentView else { return }
      clip.postsBoundsChangedNotifications = true
      scrolling = NotificationCenter.default.addObserver(
        forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.textMoved() }
      }
    }
  }
#endif
