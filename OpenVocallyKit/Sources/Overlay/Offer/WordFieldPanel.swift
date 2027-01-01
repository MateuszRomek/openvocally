#if FEATURE_LEARN_FROM_EDITS
  import AppKit

  /// The text field over an offered word, and the only overlay window that can be key. It is a window
  /// of its own because ordering the key window out is what gives the keys back to the app in front,
  /// and the capsule or the pill under it must stay.
  final class WordFieldPanel: NSPanel, NSTextFieldDelegate {
    var onReturn: () -> Void = {}
    var onCancel: () -> Void = {}
    private(set) var isOpen = false
    private let field = NSTextField()
    private let takesKeys: Bool

    /// A test passes false for `takesKeys`, so the field never takes the keyboard from the Mac.
    init(takesKeys: Bool) {
      self.takesKeys = takesKeys
      super.init(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
      // Over the pill, which is one level above the capsule.
      level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
      collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
      isOpaque = false
      backgroundColor = .clear
      hasShadow = false
      hidesOnDeactivate = false
      isReleasedWhenClosed = false
      animationBehavior = .none
      appearance = NSAppearance(named: .darkAqua)
      field.isBordered = false
      field.drawsBackground = false
      field.focusRingType = .none
      field.textColor = .white
      field.font = OfferLine.wordFont
      field.usesSingleLineMode = true
      field.cell?.isScrollable = true
      field.cell?.wraps = false
      field.delegate = self
      field.setAccessibilityLabel("Word to add")
      contentView?.addSubview(field)
    }

    override var canBecomeKey: Bool { isOpen }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// What is typed now, without the spaces around it.
    var word: String {
      (field.currentEditor()?.string ?? field.stringValue).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `highlight` is the word's, in global screen points.
    func open(_ word: String, over highlight: CGRect) {
      isOpen = true
      field.stringValue = word
      place(over: highlight)
      if takesKeys { makeKeyAndOrderFront(nil) }
      makeFirstResponder(field)
      guard let editor = field.currentEditor() as? NSTextView else { return }
      editor.insertionPointColor = .white
      editor.selectedTextAttributes = [
        .backgroundColor: NSColor.white.withAlphaComponent(OverlayMetrics.offerSelection),
        .foregroundColor: NSColor.white,
      ]
      editor.isAutomaticSpellingCorrectionEnabled = false
      editor.isContinuousSpellCheckingEnabled = false
      editor.selectAll(nil)
    }

    func place(over highlight: CGRect) {
      // A window only rests on whole points, and the word may not.
      let frame = highlight.integral
      if self.frame != frame { setFrame(frame, display: true) }
      let height = field.intrinsicContentSize.height
      // A text field insets its text by 2 points.
      let inset = OfferForm.wordInset - 2
      field.frame = CGRect(
        x: highlight.minX - frame.minX + inset, y: ((frame.height - height) / 2).rounded(),
        width: highlight.width - 2 * inset, height: height)
    }

    /// Where the typed text is, in global screen points.
    var textFrame: CGRect { convertToScreen(field.frame) }

    func end() {
      guard isOpen else { return }
      isOpen = false
      orderOut(nil)
    }

    override func resignKey() {
      super.resignKey()
      if isOpen { onCancel() }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
      switch selector {
      case #selector(NSResponder.insertNewline(_:)): onReturn()
      case #selector(NSResponder.cancelOperation(_:)): onCancel()
      case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)): break
      default: return false
      }
      return true
    }
  }
#endif
