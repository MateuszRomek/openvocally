#if FEATURE_VOCABULARY
  import AppKit
  import DesignSystem
  import SwiftUI
  import Vocabulary

  /// A dictation as native text that selects whole words, so a click, a drag, a shift-click,
  /// the arrow keys and VoiceOver all pick words, and a long dictation wraps and scrolls.
  struct DictationTextView: NSViewRepresentable {
    let dictation: DictatedText
    let pick: ClosedRange<Int>?
    let onPick: (ClosedRange<Int>?) -> Void
    /// The pick is made: the mouse button is up, or Return was pressed.
    let onFinish: () -> Void

    /// About eight lines. A longer dictation scrolls.
    private static let maxHeight: CGFloat = 176

    func makeNSView(context: Context) -> NSScrollView {
      let scroll = DictationScrollView()
      scroll.drawsBackground = false
      scroll.hasVerticalScroller = true
      scroll.autohidesScrollers = true
      scroll.documentView = WordPickingTextView.make()
      return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
      guard let view = scroll.documentView as? WordPickingTextView else { return }
      view.onPick = onPick
      view.onFinish = onFinish
      view.show(dictation, pick: pick)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
      guard let width = proposal.width, width.isFinite, width > 0,
        let view = nsView.documentView as? WordPickingTextView
      else { return nil }
      return CGSize(width: width, height: min(view.height(in: width), Self.maxHeight))
    }
  }

  /// Leaves the wheel to the page while the whole text fits.
  private final class DictationScrollView: NSScrollView {
    override func layout() {
      super.layout()
      guard let documentView, documentView.frame.width != contentView.bounds.width else { return }
      documentView.setFrameSize(NSSize(width: contentView.bounds.width, height: documentView.frame.height))
    }

    override func scrollWheel(with event: NSEvent) {
      if let documentView, documentView.frame.height > contentView.bounds.height + 1 {
        super.scrollWheel(with: event)
      } else {
        nextResponder?.scrollWheel(with: event)
      }
    }
  }

  private final class WordPickingTextView: NSTextView {
    var onPick: (ClosedRange<Int>?) -> Void = { _ in }
    var onFinish: () -> Void = {}

    private var dictation: DictatedText?
    private var pick: ClosedRange<Int>?
    /// Where an extended pick started.
    private var anchor = 0
    private var isShowing = false

    private static let font = NSFont.preferredFont(forTextStyle: .title3)

    static func make() -> WordPickingTextView {
      let storage = NSTextStorage()
      let layout = PickLayoutManager()
      let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
      container.widthTracksTextView = true
      container.lineFragmentPadding = PickLayoutManager.outset
      storage.addLayoutManager(layout)
      layout.addTextContainer(container)
      let view = WordPickingTextView(frame: .zero, textContainer: container)
      view.isEditable = false
      view.drawsBackground = false
      view.textContainerInset = .zero
      view.isVerticallyResizable = true
      view.selectedTextAttributes = [:]
      view.setAccessibilityLabel("Your last dictation")
      view.setAccessibilityHelp("Pick a word with the arrow keys, then press Return to correct it.")
      return view
    }

    func show(_ dictation: DictatedText, pick: ClosedRange<Int>?) {
      guard dictation != self.dictation || pick != self.pick else { return }
      isShowing = true
      defer { isShowing = false }
      if dictation != self.dictation {
        self.dictation = dictation
        string = dictation.text
      }
      self.pick = pick
      draw()
      let selection = pick.map(characters) ?? NSRange(location: 0, length: 0)
      if selectedRange() != selection { setSelectedRange(selection) }
    }

    func height(in width: CGFloat) -> CGFloat {
      guard let textContainer, let layoutManager else { return 0 }
      // SwiftUI asks about widths that the view never gets.
      let size = textContainer.size
      defer { textContainer.size = size }
      textContainer.size = NSSize(width: width, height: size.height)
      layoutManager.ensureLayout(for: textContainer)
      return ceil(layoutManager.usedRect(for: textContainer).height)
    }

    private func draw() {
      guard let textStorage, let dictation else { return }
      let paragraph = NSMutableParagraphStyle()
      paragraph.lineSpacing = LineSpacing.reading.points
      let all = NSRange(location: 0, length: textStorage.length)
      textStorage.beginEditing()
      textStorage.setAttributes(
        [.font: Self.font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph], range: all)
      for word in dictation.words where word.term != nil {
        textStorage.addAttributes(
          [
            .font: NSFont.systemFont(ofSize: Self.font.pointSize, weight: .semibold),
            .underlineStyle: NSUnderlineStyle([.single, .patternDot]).rawValue,
            .underlineColor: NSColor.secondaryLabelColor,
          ], range: NSRange(word.range))
      }
      if let pick {
        textStorage.addAttributes(
          [
            .backgroundColor: NSColor(SemanticColor.accent.color),
            .foregroundColor: NSColor(SemanticColor.onAccent.color),
          ], range: characters(pick))
      }
      textStorage.endEditing()
    }

    // MARK: Picking

    private func characters(_ pick: ClosedRange<Int>) -> NSRange {
      guard let words = dictation?.words, words.indices.contains(pick.upperBound) else { return NSRange() }
      return NSRange(words[pick.lowerBound].range.lowerBound..<words[pick.upperBound].range.upperBound)
    }

    /// The words a selection touches. An insertion point touches the word on either side.
    private func words(touching range: NSRange) -> ClosedRange<Int>? {
      guard let words = dictation?.words else { return nil }
      let touches = { (word: DictatedText.Word) in
        range.length == 0
          ? word.range.lowerBound <= range.location && range.location <= word.range.upperBound
          : word.range.overlaps(range.lowerBound..<range.upperBound)
      }
      guard let first = words.firstIndex(where: touches), let last = words.lastIndex(where: touches) else {
        return nil
      }
      return first...last
    }

    private func report(_ pick: ClosedRange<Int>?) {
      guard pick != self.pick else { return }
      self.pick = pick
      draw()
      onPick(pick)
    }

    override func selectionRange(
      forProposedRange proposed: NSRange, granularity: NSSelectionGranularity
    ) -> NSRange {
      let range = super.selectionRange(forProposedRange: proposed, granularity: granularity)
      return words(touching: range).map(characters) ?? range
    }

    override func setSelectedRanges(
      _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool
    ) {
      super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
      guard !isShowing, let range = ranges.first?.rangeValue else { return }
      report(words(touching: range))
    }

    override func mouseDown(with event: NSEvent) {
      guard isOnText(convert(event.locationInWindow, from: nil)) else {
        report(nil)
        return
      }
      super.mouseDown(with: event)
      guard let pick else { return }
      anchor = pick.lowerBound
      onFinish()
    }

    /// Beside a short line there is no word, though AppKit would take the nearest one.
    private func isOnText(_ point: NSPoint) -> Bool {
      guard let layoutManager, let textContainer, layoutManager.numberOfGlyphs > 0 else { return false }
      let glyph = layoutManager.glyphIndex(for: point, in: textContainer)
      return layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil).contains(point)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
      let extends = event.modifierFlags.contains(.shift)
      switch event.specialKey {
      case .leftArrow: move(extends: extends) { $0 - 1 }
      case .rightArrow: move(extends: extends) { $0 + 1 }
      case .upArrow: move(extends: extends) { [self] in word(onLine: -1, from: $0) }
      case .downArrow: move(extends: extends) { [self] in word(onLine: 1, from: $0) }
      case .carriageReturn, .enter: onFinish()
      case _ where event.charactersIgnoringModifiers == "\u{1B}": report(nil)
      default: super.keyDown(with: event)
      }
    }

    private func move(extends: Bool, to next: (Int) -> Int) {
      guard let words = dictation?.words, !words.isEmpty else { return }
      let target: Int
      if let pick {
        let head = pick.lowerBound == anchor ? pick.upperBound : pick.lowerBound
        target = min(max(next(head), 0), words.count - 1)
      } else {
        target = 0
      }
      if !extends || pick == nil { anchor = target }
      let characters = characters(min(anchor, target)...max(anchor, target))
      setSelectedRange(characters)
      scrollRangeToVisible(characters)
    }

    private func word(onLine offset: CGFloat, from index: Int) -> Int {
      guard let layoutManager, let textContainer else { return index }
      let glyphs = layoutManager.glyphRange(
        forCharacterRange: characters(index...index), actualCharacterRange: nil)
      let place = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
      let point = NSPoint(x: place.midX, y: place.midY + offset * place.height)
      guard point.y > 0, point.y < layoutManager.usedRect(for: textContainer).maxY else { return index }
      let character = layoutManager.characterIndex(
        for: point, in: textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
      return words(touching: NSRange(location: character, length: 0))?.lowerBound ?? index
    }
  }

  /// Draws a pick with rounded corners, a little wider than its letters.
  final class PickLayoutManager: NSLayoutManager {
    static let outset: CGFloat = 2

    override func fillBackgroundRectArray(
      _ rects: UnsafePointer<NSRect>, count: Int, forCharacterRange range: NSRange, color: NSColor
    ) {
      let height = textStorage?.attribute(.font, at: range.location, effectiveRange: nil)
        .flatMap { $0 as? NSFont }.map(defaultLineHeight(for:))
      // The fill would hide a full stop right after the word.
      let next = range.location + range.length
      let isSpaceAfter =
        textStorage.map { next >= $0.length || $0.mutableString.character(at: next) == 32 }
        ?? true
      color.setFill()
      for rect in UnsafeBufferPointer(start: rects, count: count) {
        var rect = rect.insetBy(dx: -Self.outset, dy: 0)
        if !isSpaceAfter { rect.size.width -= Self.outset }
        // Without the space between lines.
        rect.size.height = min(rect.height, height ?? rect.height)
        NSBezierPath(roundedRect: rect, xRadius: Space.xs.points, yRadius: Space.xs.points).fill()
      }
    }
  }
#endif
