/// Tells ordinary words from misheard terms.
public protocol WordDictionary: Sendable {
  /// The ordinary ones among `words`, which are all from `text`. A word the dictionary cannot
  /// answer for within `patience` counts as ordinary, because the corrector leaves ordinary words alone.
  func ordinaryWords(among words: Set<String>, in text: String, patience: Duration) async -> Set<String>
}
