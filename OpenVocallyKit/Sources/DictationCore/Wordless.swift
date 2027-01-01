#if FEATURE_LEARN_FROM_EDITS
  /// Holds words of the person, and prints only its name, so that they never end up in a log.
  public protocol Wordless: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {}

  extension Wordless {
    public var description: String { String(describing: Self.self) }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
  }
#endif
