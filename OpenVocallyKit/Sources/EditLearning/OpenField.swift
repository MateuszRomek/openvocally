#if FEATURE_LEARN_FROM_EDITS
  import ApplicationServices
  import DictationCore

  /// A text field of another app, and the only way to its text.
  struct OpenField {
    let element: AXUIElement
    /// For one search of a word's place, which can take hundreds of questions. `stop` waits for it.
    private static let longestSearch: Duration = .milliseconds(500)

    private let apps: any OtherApps
    private var searchEnd: HostTime?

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
      } catch .missing {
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
    func spot(of word: Range<String.Index>, in text: FieldText) throws(ReadFailure) -> WordSpot? {
      var search = self
      search.searchEnd = HostTime.now().advanced(by: Self.longestSearch)
      return try search.find(word, in: text)
    }

    private func find(_ word: Range<String.Index>, in text: FieldText) throws(ReadFailure) -> WordSpot? {
      try admit()
      guard let sight = try sight(), let place = try rect(of: word, in: text), sight.contains(place)
      else { return nil }
      var caret: CGRect?
      if let typed = text.selection.flatMap({ text.word(before: $0.lowerBound) }) {
        caret = typed == word ? place : try rect(of: typed, in: text)
      }
      return WordSpot(word: Self.onScreen(place), caret: caret.map(Self.onScreen))
    }

    /// Nil when the app does not say. Throws when it does not answer in time, or when the search has taken
    /// too long, and that ends the search.
    private func ask(
      _ name: String, at range: NSRange? = nil, of element: AXUIElement
    ) throws(ReadFailure) -> CFTypeRef? {
      if let searchEnd, searchEnd <= .now() { throw .busy }
      do {
        guard let range else { return try apps.value(name, of: element) }
        return try apps.value(name, at: range, of: element)
      } catch .busy {
        throw .busy
      } catch {
        return nil
      }
    }

    /// The part of the field that its window shows. A text view has the height of its whole text, and the
    /// scroll area around it does not.
    private func sight() throws(ReadFailure) -> CGRect? {
      guard var sight = try frame(of: element) else { return nil }
      if let window = try ask(kAXWindowAttribute, of: element).flatMap(asElement),
        let frame = try frame(of: window)
      {
        sight = sight.intersection(frame)
      }
      if let parent = try ask(kAXParentAttribute, of: element).flatMap(asElement),
        try string(kAXRoleAttribute, of: parent) == kAXScrollAreaRole, let frame = try frame(of: parent)
      {
        sight = sight.intersection(frame)
      }
      // A point of slack for rounding.
      return sight.insetBy(dx: -1, dy: -1)
    }

    private func string(_ name: String, of element: AXUIElement) throws(ReadFailure) -> String? {
      try ask(name, of: element) as? String
    }

    private func frame(of element: AXUIElement) throws(ReadFailure) -> CGRect? {
      guard let origin = try ask(kAXPositionAttribute, of: element).flatMap(CGPoint.init),
        let size = try ask(kAXSizeAttribute, of: element).flatMap(CGSize.init)
      else { return nil }
      return CGRect(origin: origin, size: size)
    }

    private func rect(of range: Range<String.Index>, in text: FieldText) throws(ReadFailure) -> CGRect? {
      let word = text.string[range]
      if let rect = try rect(of: word, at: NSRange(range, in: text.string), in: element) { return rect }
      // ChatGPT, Claude and Discord answer for the pieces of text in the field, and not for the field.
      let places = text.string.ranges(of: word)
      guard let index = places.firstIndex(of: range) else { return nil }
      let pieces = try pieces(holding: word)
      guard pieces.count == places.count else { return nil }
      return try rect(of: word, at: pieces[index].range, in: pieces[index].element)
    }

    private func rect(
      of word: Substring, at range: NSRange, in element: AXUIElement
    ) throws(ReadFailure) -> CGRect? {
      func bounds(_ range: NSRange) throws(ReadFailure) -> CGRect? {
        try ask(kAXBoundsForRangeParameterizedAttribute, at: range, of: element).flatMap(CGRect.init)
      }
      let found = try ask(kAXStringForRangeParameterizedAttribute, at: range, of: element) as? String
      guard let found, FieldText.plain(found) == word, let rect = try bounds(range),
        let letter = try bounds(NSRange(location: range.location, length: 1)), !rect.isEmpty
      else { return nil }
      // An app may answer with the whole field, or with both lines of a word that is broken in two.
      guard range.length == 1 || letter.width < rect.width, rect.height < letter.height * 1.5 else {
        return nil
      }
      return rect
    }

    /// Every place of `word` in the pieces of text inside the field, in the order of the text.
    private func pieces(
      holding word: Substring
    ) throws(ReadFailure) -> [(element: AXUIElement, range: NSRange)] {
      var found: [(AXUIElement, NSRange)] = []
      var left = [element]
      var seen = 0
      while let next = left.popLast(), seen < Self.mostPieces {
        seen += 1
        if try string(kAXRoleAttribute, of: next) == kAXStaticTextRole,
          let string = try string(kAXValueAttribute, of: next)
        {
          let text = FieldText.plain(string)
          found += text.ranges(of: word).map { (next, NSRange($0, in: text)) }
        } else if let children = try ask(kAXChildrenAttribute, of: next) as? [AXUIElement] {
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
