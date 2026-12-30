import Foundation
import VocabularyCore

/// A dictation split into the words a person can pick. A place that the vocabulary changed is one
/// word, however many words the term or the speech has. Ranges are UTF-16 offsets, as AppKit's are.
public struct DictatedText: Sendable, Equatable {
  public struct Word: Sendable, Equatable {
    /// In `text`, without the punctuation around the word.
    public let range: Range<Int>
    /// The same place in `heard`.
    let heard: Range<Int>
    /// The user's term that was written here.
    public let term: String?
  }

  public let text: String
  let heard: String
  public let words: [Word]

  init(_ corrected: CorrectedText) {
    text = corrected.text
    heard = corrected.heard
    var words: [Word] = []
    var start = 0
    var heardStart = 0
    for (index, part) in corrected.parts.enumerated() {
      let length = part.text.utf16.count
      let heardLength = part.heard.utf16.count
      switch part {
      case .kept(let text):
        // `'s` after a term and `(` before one belong to the term's word.
        let found = Self.words(
          in: text, joinsPrevious: index > 0, joinsNext: index < corrected.parts.count - 1)
        words += found.map {
          Word(
            range: $0.lowerBound + start..<$0.upperBound + start,
            heard: $0.lowerBound + heardStart..<$0.upperBound + heardStart, term: nil)
        }
      case .changed(_, _, let term):
        words.append(
          Word(range: start..<start + length, heard: heardStart..<heardStart + heardLength, term: term))
      }
      start += length
      heardStart += heardLength
    }
    self.words = words
  }

  /// What was heard from the first to the last of the picked words.
  func heard(in pick: ClosedRange<Int>) -> String {
    let place = heardPlace(of: pick)
    let units = Array(heard.utf16)[place]
    return String(decoding: units, as: UTF16.self)
  }

  func heardPlace(of pick: ClosedRange<Int>) -> Range<Int> {
    words[pick.lowerBound].heard.lowerBound..<words[pick.upperBound].heard.upperBound
  }

  private static let punctuation = CharacterSet(charactersIn: ".,!?;:…\"'()[]{}«»„”“’‘-–—")

  private static func words(in text: String, joinsPrevious: Bool, joinsNext: Bool) -> [Range<Int>] {
    var pieces = text.split(whereSeparator: \.isWhitespace)
    if joinsPrevious, text.first?.isWhitespace == false, !pieces.isEmpty { pieces.removeFirst() }
    if joinsNext, text.last?.isWhitespace == false, !pieces.isEmpty { pieces.removeLast() }
    return pieces.compactMap { piece in
      let isPunctuation = { (character: Character) in
        character.unicodeScalars.allSatisfy(punctuation.contains)
      }
      let word = piece.drop(while: isPunctuation)
      guard let last = word.lastIndex(where: { !isPunctuation($0) }) else { return nil }
      let end = text.index(after: last)
      return word.startIndex.utf16Offset(in: text)..<end.utf16Offset(in: text)
    }
  }
}
