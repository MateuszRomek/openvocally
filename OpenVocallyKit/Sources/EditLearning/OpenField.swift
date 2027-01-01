#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices
  import DictationCore

  /// A text field of another app, and the only way to its text.
  struct OpenField {
    let element: AXUIElement
    private let apps: any OtherApps

    /// Throws for a field that is never read.
    init(_ element: AXUIElement, in apps: any OtherApps) throws(ReadFailure) {
      self.element = element
      self.apps = apps
      try admit()
    }

    /// Asks everything that can refuse the field before its text, and again at every reading: a page can
    /// turn a field into a password field, and a text grows.
    private func admit() throws(ReadFailure) {
      guard try subrole() != kAXSecureTextFieldSubrole, !apps.isSecureInputOn,
        try apps.isSettable(kAXValueAttribute, of: element),
        let length = try apps.value(kAXNumberOfCharactersAttribute, of: element) as? Int,
        length <= FieldText.longest
      else { throw .refused }
    }

    private func subrole() throws(ReadFailure) -> String? {
      do {
        return try apps.value(kAXSubroleAttribute, of: element) as? String
      } catch .refused {
        return nil
      }
    }

    func read() throws(ReadFailure) -> FieldText {
      try admit()
      guard let string = try apps.value(kAXValueAttribute, of: element) as? String else { throw .refused }
      let selection = (try? apps.value(kAXSelectedTextRangeAttribute, of: element)).flatMap(NSRange.init)
      guard let text = FieldText(string, selection: selection) else { throw .refused }
      return text
    }

    // MARK: Places

    /// Nil when the app does not say where exactly this word is, or the word is out of sight.
    func spot(of word: Range<String.Index>, in text: FieldText) -> WordSpot? {
      guard (try? admit()) != nil, let sight, let place = rect(of: word, in: text), sight.contains(place)
      else { return nil }
      let typed = text.selection.flatMap { text.word(before: $0.lowerBound) }
      let caret = typed == word ? place : typed.flatMap { rect(of: $0, in: text) }
      return WordSpot(word: Self.onScreen(place), caret: caret.map(Self.onScreen))
    }

    /// The part of the field that its window shows. A text view has the height of its whole text, and the
    /// scroll area around it does not.
    private var sight: CGRect? {
      guard var sight = frame(of: element) else { return nil }
      let parent = (try? apps.element(kAXParentAttribute, of: element)).flatMap {
        string(kAXRoleAttribute, of: $0) == kAXScrollAreaRole ? $0 : nil
      }
      for outer in [parent, try? apps.element(kAXWindowAttribute, of: element)] {
        if let frame = outer.flatMap(frame) { sight = sight.intersection(frame) }
      }
      // A point of slack for rounding.
      return sight.insetBy(dx: -1, dy: -1)
    }

    private func string(_ name: String, of element: AXUIElement) -> String? {
      (try? apps.value(name, of: element)) as? String
    }

    private func frame(of element: AXUIElement) -> CGRect? {
      guard let origin = (try? apps.value(kAXPositionAttribute, of: element)).flatMap(CGPoint.init),
        let size = (try? apps.value(kAXSizeAttribute, of: element)).flatMap(CGSize.init)
      else { return nil }
      return CGRect(origin: origin, size: size)
    }

    private func rect(of range: Range<String.Index>, in text: FieldText) -> CGRect? {
      let word = text.string[range]
      if let rect = rect(of: word, at: NSRange(range, in: text.string), in: element) { return rect }
      // ChatGPT, Claude and Discord answer for the pieces of text in the field, and not for the field.
      let places = text.string.ranges(of: word)
      guard let index = places.firstIndex(of: range) else { return nil }
      let pieces = pieces(holding: word)
      guard pieces.count == places.count else { return nil }
      return rect(of: word, at: pieces[index].range, in: pieces[index].element)
    }

    private func rect(of word: Substring, at range: NSRange, in element: AXUIElement) -> CGRect? {
      func bounds(_ range: NSRange) -> CGRect? {
        let value = try? apps.value(kAXBoundsForRangeParameterizedAttribute, at: range, of: element)
        return value.flatMap(CGRect.init)
      }
      let found = try? apps.value(kAXStringForRangeParameterizedAttribute, at: range, of: element)
      guard let found = found as? String, FieldText.plain(found) == word, let rect = bounds(range),
        let letter = bounds(NSRange(location: range.location, length: 1)), !rect.isEmpty
      else { return nil }
      // An app may answer with the whole field, or with both lines of a word that is broken in two.
      guard range.length == 1 || letter.width < rect.width, rect.height < letter.height * 1.5 else {
        return nil
      }
      return rect
    }

    /// Every place of `word` in the pieces of text inside the field, in the order of the text.
    private func pieces(holding word: Substring) -> [(element: AXUIElement, range: NSRange)] {
      var found: [(AXUIElement, NSRange)] = []
      var left = [element]
      var seen = 0
      while let next = left.popLast(), seen < Self.mostPieces {
        seen += 1
        if string(kAXRoleAttribute, of: next) == kAXStaticTextRole,
          let string = string(kAXValueAttribute, of: next)
        {
          let text = FieldText.plain(string)
          found += text.ranges(of: word).map { (next, NSRange($0, in: text)) }
        } else if let children = (try? apps.value(kAXChildrenAttribute, of: next)) as? [AXUIElement] {
          left += children.reversed()
        }
      }
      return left.isEmpty ? found : []
    }

    private static let mostPieces = 300

    /// Accessibility counts from the top of the main display, and AppKit from its bottom.
    private static func onScreen(_ rect: CGRect) -> CGRect {
      CGRect(
        x: rect.minX, y: CGDisplayBounds(CGMainDisplayID()).height - rect.maxY, width: rect.width,
        height: rect.height)
    }
  }

  // MARK: Values of Accessibility

  extension NSRange {
    fileprivate init?(_ value: CFTypeRef) {
      var range = CFRange()
      guard read(value, .cfRange, into: &range), range.location >= 0, range.length >= 0 else { return nil }
      self.init(location: range.location, length: range.length)
    }
  }

  extension CGPoint {
    fileprivate init?(_ value: CFTypeRef) {
      self.init()
      guard read(value, .cgPoint, into: &self) else { return nil }
    }
  }

  extension CGSize {
    fileprivate init?(_ value: CFTypeRef) {
      self.init()
      guard read(value, .cgSize, into: &self) else { return nil }
    }
  }

  extension CGRect {
    fileprivate init?(_ value: CFTypeRef) {
      self.init()
      guard read(value, .cgRect, into: &self) else { return nil }
    }
  }

  private func read<Value: BitwiseCopyable>(
    _ value: CFTypeRef, _ type: AXValueType, into result: inout Value
  ) -> Bool {
    CFGetTypeID(value) == AXValueGetTypeID()
      && AXValueGetValue(unsafeDowncast(value, to: AXValue.self), type, &result)
  }
#endif
