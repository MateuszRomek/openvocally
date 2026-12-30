import Foundation

/// The rough sound of a word, the same for Polish and English spelling, one ASCII byte per sound.
/// `S` is sz, ś and sh; `C` is cz, ć and ch; `J` is dż and dź; `Z` is ż, rz and ź; `v` is w, v and
/// ł; `i` is i, j and y. Other letters stand for themselves, and a repeated sound counts once.
struct SoundKey: Sendable, Equatable {
  static let longest = 60

  private(set) var sounds: [UInt8] = []
  /// One bit per sound in the key, to rule out distant keys without comparing them.
  private(set) var mask: UInt64 = 0

  /// Every letter has a sound here. A key without the Cyrillic or Japanese letters of a word would say that
  /// the word sounds like its other letters alone.
  private(set) var isComplete = true

  var count: Int { sounds.count }

  init(_ word: String) {
    let letters = Array(word.lowercased())
    sounds.reserveCapacity(letters.count)
    var index = 0
    while index < letters.count {
      let next = index + 1 < letters.count ? letters[index + 1] : " "
      let afterNext = index + 2 < letters.count ? letters[index + 2] : " "
      if let sound = Self.pairs[Pair(letters[index], next)] {
        append(sound)
        index += 2
      } else if next == "i", let sound = Self.softened[letters[index]], Self.vowels.contains(afterNext) {
        append(sound)
        index += 2
      } else {
        append(letters[index], before: next)
        index += 1
      }
    }
  }

  private struct Pair: Hashable {
    let first: Character
    let second: Character

    init(_ first: Character, _ second: Character) {
      self.first = first
      self.second = second
    }
  }

  private static let pairs: [Pair: String] = [
    Pair("s", "z"): "S", Pair("s", "h"): "S", Pair("c", "z"): "C", Pair("c", "h"): "C",
    Pair("d", "ż"): "J", Pair("d", "ź"): "J", Pair("r", "z"): "Z", Pair("z", "h"): "Z",
    Pair("p", "h"): "f", Pair("t", "h"): "t", Pair("c", "k"): "k", Pair("q", "u"): "kv",
    Pair("o", "o"): "u", Pair("o", "u"): "u", Pair("e", "e"): "i",
  ]
  private static let softened: [Character: String] = ["s": "S", "c": "C", "z": "Z"]
  private static let vowels: Set<Character> = ["a", "e", "o", "u", "ó", "ą", "ę"]
  private static let singles: [Character: String] = [
    "ś": "S", "ć": "C", "ż": "Z", "ź": "Z", "q": "k", "x": "ks", "w": "v", "ł": "v", "ó": "u", "ą": "o",
    "ę": "e", "ń": "n", "y": "i", "j": "i",
  ]

  private mutating func append(_ letter: Character, before next: Character) {
    if letter == "c" {
      append("eiyę".contains(next) ? "s" : "k")
    } else if let sound = Self.singles[letter] {
      append(sound)
    } else if letter.isASCII {
      append(String(letter))
    } else {
      let plain = String(letter).folding(options: .diacriticInsensitive, locale: nil)
      if plain.isEmpty || !plain.allSatisfy(\.isASCII) { isComplete = false } else { append(plain) }
    }
  }

  private mutating func append(_ symbols: String) {
    for symbol in symbols.utf8 where sounds.last != symbol {
      sounds.append(symbol)
      mask |= 1 << UInt64(symbol & 63)
    }
  }
}

extension SoundKey {
  /// How far apart two keys are, in half steps: 1 for a close sound such as `b` for `p`, 2 for
  /// another sound or a missing one. Nil when it is over `limit`. `row` is scratch space of
  /// `longest + 1`, reused because a long text compares many thousand keys.
  func distance(to other: SoundKey, limit: Int, row: inout [Int]) -> Int? {
    // Each sound that only one side has costs at least a half step.
    guard (mask & ~other.mask).nonzeroBitCount <= limit, (other.mask & ~mask).nonzeroBitCount <= limit
    else { return nil }
    row[0] = 0
    for index in other.sounds.indices { row[index + 1] = row[index] + Self.gap(other.sounds[index]) }
    for sound in sounds {
      var diagonal = row[0]
      row[0] += Self.gap(sound)
      var least = row[0]
      for index in other.sounds.indices {
        let heard = other.sounds[index]
        let best = min(
          diagonal + Self.cost(sound, heard), row[index + 1] + Self.gap(sound), row[index] + Self.gap(heard))
        diagonal = row[index + 1]
        row[index + 1] = best
        least = min(least, best)
      }
      if least > limit { return nil }
    }
    return row[other.count] <= limit ? row[other.count] : nil
  }

  /// `h` is often silent.
  private static func gap(_ sound: UInt8) -> Int { sound == UInt8(ascii: "h") ? 1 : 2 }

  private static func cost(_ a: UInt8, _ b: UInt8) -> Int { a == b ? 0 : Int(costs[Int(a) << 7 | Int(b)]) }

  private static let costs: [UInt8] = {
    var table = [UInt8](repeating: 2, count: 128 * 128)
    let vowels = Array("aeiou".utf8)
    let close = ["bp", "dt", "gk", "sz", "fv", "Ss", "CS", "SZ", "Zz", "JZ", "CJ", "mn"].map {
      Array($0.utf8)
    }
    let vowelPairs = vowels.flatMap { a in vowels.map { [a, $0] } }
    for pair in close + vowelPairs {
      table[Int(pair[0]) << 7 | Int(pair[1])] = 1
      table[Int(pair[1]) << 7 | Int(pair[0])] = 1
    }
    return table
  }()
}
