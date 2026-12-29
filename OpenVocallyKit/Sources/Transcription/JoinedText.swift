/// Joins the texts of a recording's parts, in order.
enum JoinedText {
  /// Joins with a space, except where either side is Chinese or Japanese, which put none between
  /// words. That covers a Latin word beside Japanese too. Korean keeps the space.
  static func join(_ parts: [String]) -> String {
    parts.reduce(into: "") { joined, part in
      if let last = joined.unicodeScalars.last, let first = part.unicodeScalars.first,
        !isUnspaced(last), !isUnspaced(first)
      {
        joined += " "
      }
      joined += part
    }
  }

  private static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    // CJK punctuation, kana and bopomofo, up to the Korean letters at U+3130.
    case 0x3000...0x312F, 0x31A0...0x31FF: true
    // Full-width forms and half-width kana, up to the half-width Korean letters at U+FFA0.
    case 0xFF01...0xFF9F: true
    default: scalar.properties.isIdeographic
    }
  }
}
