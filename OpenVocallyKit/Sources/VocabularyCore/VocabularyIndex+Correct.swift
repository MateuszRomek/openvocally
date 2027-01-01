extension VocabularyIndex {
  /// Finds what in `text` may be a term written another way. Finds nothing in a cancelled task.
  public func correction(of text: String) -> Correction {
    guard !isEmpty else { return Correction(of: text, candidates: []) }
    let words = Word.words(in: text[...])
    let shortened = words.map { $0.withoutContraction(in: text) }
    var candidates: [Correction.Candidate] = []
    var closest: [Span.Sound: Match?] = [:]
    for first in words.indices where !words[first].isGluedBefore {
      guard !Task.isCancelled else { return Correction(of: text, candidates: []) }
      var letters = ""
      var breaks: Set<Int> = []
      var hasDot = false
      for last in first..<min(first + longestSpan, words.count) {
        if last > first {
          let gap = words[last - 1].gap
          guard gap != .barrier else { break }
          breaks.insert(letters.count)
          hasDot = hasDot || gap == .dot
        }
        let before = letters
        letters += words[last].lower
        func addCandidates(lastWord: Word, letters: String, contraction: Span.Contraction) {
          let span = Span(
            text: text, words: words, range: first..<(last + 1), last: lastWord, letters: letters,
            breaks: breaks, hasDot: hasDot, contraction: contraction)
          let sameLetters = candidatesWithSameLetters(span)
          candidates += sameLetters
          // One without objections already wins these words.
          if !hasDot, !span.isPartOfMore, sameLetters.last.map({ !$0.objections.isEmpty }) ?? true,
            let close = closestCandidate(span, known: &closest)
          {
            candidates.append(close)
          }
        }
        if let word = shortened[last] {
          addCandidates(lastWord: word, letters: before + word.lower, contraction: .setAside)
          if hasContractions {
            addCandidates(lastWord: words[last], letters: letters, contraction: .ofTheTerm)
          }
        } else {
          addCandidates(lastWord: words[last], letters: letters, contraction: .none)
        }
      }
    }
    return Correction(of: text, candidates: candidates)
  }

  private struct Match {
    let form: Int
    let ending: String
    let distance: Double
  }

  /// Neighboring words read as one.
  private struct Span {
    /// What the `'s` at the end of the last word is.
    enum Contraction {
      case none
      /// Not part of the span. It stays in the text.
      case setAside
      /// Part of a term such as `McDonald's`.
      case ofTheTerm
    }

    /// What the closest sound depends on.
    struct Sound: Hashable {
      let letters: String
      let lastLength: Int
      let wordCount: Int
      let endsWithFunctionWord: Bool
      let contraction: Contraction
    }

    let text: String
    let words: [Word]
    let range: Range<Int>
    let last: Word
    let letters: String
    let breaks: Set<Int>
    let hasDot: Bool
    let contraction: Contraction

    var isSplit: Bool { range.count > 1 }
    var first: Word { isSplit ? words[range.lowerBound] : last }
    var heard: [Word] { words[range].dropLast() + [last] }
    var sound: Sound {
      Sound(
        letters: letters, lastLength: last.lower.count, wordCount: range.count,
        endsWithFunctionWord: endsWithFunctionWord, contraction: contraction)
    }

    func mayBe(_ form: Form, of term: Term) -> Bool {
      switch contraction {
      case .none: true
      case .setAside: !term.isContraction
      case .ofTheTerm: form.isContraction
      }
    }

    /// Before a slash, or several words before a hyphen: "in post-processing" is not InPost.
    var isPartOfMore: Bool { last.isGluedAfter || isSplit && last.gap == .hyphen }

    /// Whether `form` can be a part of more: it is a wrong spelling with these gaps, or the text has the term
    /// already, and another term must not claim a word of it.
    func isPart(_ form: Form, writtenAs term: String, at place: Range<String.Index>) -> Bool {
      !last.isGluedAfter && isWrongSpelling(form) || text[place] == term
    }

    func isWrongSpelling(_ form: Form) -> Bool { form.wrongSpellingGaps == breaks }

    /// "ape is" is not "ape i" with an `s`, but "Riak-ta" is Reacta.
    var endsWithFunctionWord: Bool {
      isSplit && words[range.upperBound - 2].gap == .space && FunctionWords.contains(last.lower)
    }

    /// The letters as a stem and an ending, shortest ending first. An ending is never a word.
    var readings: [(stem: Substring, ending: String)] {
      let isWhole = contraction != .none || endsWithFunctionWord
      return (0...(isWhole ? 0 : Ending.longest)).compactMap { length in
        guard length < letters.count, length == 0 || length < last.lower.count else { return nil }
        let stem = letters.dropLast(length)
        let ending = String(letters.suffix(length))
        return Ending.all.contains(ending) && Ending.fits(ending, after: stem) ? (stem, ending) : nil
      }
    }

    /// Where the span and the symbols of `term` around it stand in the text. Nil when the symbols
    /// there make it another name: `C#` is not C++.
    func place(of term: Term) -> Range<String.Index>? {
      var place = first.range.lowerBound..<last.range.upperBound
      if !term.leadingSymbols.isEmpty {
        let before = text[..<place.lowerBound]
        let count = (0...term.leadingSymbols.count).last { before.hasSuffix(term.leadingSymbols.suffix($0)) }
        place = text.index(place.lowerBound, offsetBy: -(count ?? 0))..<place.upperBound
      }
      if !term.trailingSymbols.isEmpty {
        let after = text[place.upperBound...]
        let count = (0...term.trailingSymbols.count).last { after.hasPrefix(term.trailingSymbols.prefix($0)) }
        place = place.lowerBound..<text.index(place.upperBound, offsetBy: count ?? 0)
        if let next = text[place.upperBound...].first, "+#".contains(next) { return nil }
      }
      return place
    }

    /// "in Tail Scale", but not "if I phone you".
    var isCapitalizedName: Bool {
      !first.startsSentence && first.lower != "i" && first.original.first?.isUppercase == true
    }

    var sentence: ArraySlice<Word> {
      let start = words[...range.lowerBound].lastIndex(where: \.startsSentence) ?? 0
      let end = words[range.upperBound...].firstIndex(where: \.startsSentence) ?? words.count
      return words[start..<end]
    }
  }

  /// Matches over case, spacing and joined or split words. Stops at the first without objections.
  private func candidatesWithSameLetters(_ span: Span) -> [Correction.Candidate] {
    var found: [Correction.Candidate] = []
    for (stem, ending) in span.readings {
      for index in formsByLetters[String(stem)] ?? [] where forms[index].endings.contains(ending) {
        let form = forms[index]
        let term = terms[form.term]
        guard span.mayBe(form, of: term), let place = span.place(of: term) else { continue }
        // EUNIC is not Eunice.
        if form.sparesOrdinary, !span.text[place].contains(where: \.isLowercase) { continue }
        if !span.isSplit, form.wrongSpellingGaps == nil,
          span.text[place].hasPrefix(term.text.dropLast(form.cut))
        {
          return found + [candidate(span, form, ending, at: place, isWritten: true)]
        }
        if span.isPartOfMore,
          !span.isPart(form, writtenAs: written(form, ending: ending, in: span), at: place)
        {
          continue
        }
        if span.isSplit, !span.breaks.isSubset(of: form.breaks), span.hasDot || span.letters.count < 5 {
          continue
        }
        let objections =
          span.isWrongSpelling(form) && !form.sparesOrdinary
          ? [] : objections(to: form, ending: ending, in: span)
        found.append(candidate(span, form, ending, at: place, objections: objections))
        if objections.isEmpty { return found }
      }
    }
    return found
  }

  private func objections(to form: Form, ending: String, in span: Span) -> [Correction.Objection] {
    guard span.isSplit else {
      // "Github" is GitHub in another case, whatever the dictionary says about that case. "Rodos"
      // is not RODO with an ending.
      return ending.isEmpty && form.wrongSpellingGaps == nil
        ? [Correction.Objection(span.first.lower)] : [Correction.Objection([span.first])]
    }
    // "kod eks" for a listed "kodeks"
    if form.wrongSpellingGaps != nil || form.sparesOrdinary { return [Correction.Objection(span.heard)] }
    let term = terms[form.term]
    guard term.wordCount == 1 else { return [] }
    // "roll back the change", "in post"
    if term.isPlain || FunctionWords.edges.contains(span.first.lower) {
      return [Correction.Objection(span.heard)]
    }
    // "super sprawa" for SuperSprawa. The Polish dictionary has "change" and "set" too.
    if FunctionWords.isPolish(span.sentence) {
      return Correction.Objection.onlyPolish(span.heard)
    }
    return lacksSign(span, form) ? [Correction.Objection(span.heard)] : []
  }

  /// Whether nothing around a split term, such as `use state` for useState, shows that it is the term
  /// rather than English words.
  private func lacksSign(_ span: Span, _ form: Form) -> Bool {
    let term = terms[form.term]
    if span.isCapitalizedName { return false }
    // "the tail scale": nothing in Tailscale says that it is two words.
    guard span.breaks.isSubset(of: form.breaks) else { return true }
    guard !span.first.startsSentence else { return term.isCamelCase }
    let previous = span.words[span.range.lowerBound - 1]
    return term.isCamelCase
      ? !FunctionWords.beforeName.contains(previous.lower) : FunctionWords.precedesVerb(previous)
  }

  private func closestCandidate(
    _ span: Span, known: inout [Span.Sound: Match?]
  ) -> Correction.Candidate? {
    if span.isSplit,
      FunctionWords.edges.contains(span.first.lower) || FunctionWords.edges.contains(span.last.lower)
    {
      return nil
    }
    let sound = span.sound
    let match = known[sound] ?? closestMatch(span)
    known[sound] = .some(match)
    guard let match else { return nil }
    let form = forms[match.form]
    let term = terms[form.term]
    guard let place = span.place(of: term) else { return nil }
    var objections = [Correction.Objection(span.heard)]
    // Linear and Szczygieł are ordinary words too, and the ordinary one may be what was said.
    if term.wordCount == 1, !term.isPlain { objections.append(Correction.Objection(term.text.lowercased())) }
    // The same sound in other letters still ranks after the same letters.
    return candidate(
      span, form, match.ending, at: place, distance: max(0.001, match.distance), objections: objections,
      isWritten: !span.isSplit && isOtherForm(span.last.original, of: term.text, match))
  }

  /// Whether `word` is right already: the person may have listed the name with an ending, and this is the name
  /// with another one, such as Tailwindem for a listed Tailwinda.
  private func isOtherForm(_ word: String, of term: String, _ match: Match) -> Bool {
    let (word, term) = (word.lowercased(), term.lowercased())
    guard !Ending.bases(of: word).union([word]).isDisjoint(with: Ending.bases(of: term).union([term]))
    else { return false }
    // "Netlifem" becomes Netlify'em, but Grafana must not become "Grafanie'a".
    let end = term.dropFirst(term.commonPrefix(with: word).count)
    guard match.ending.isEmpty || end.count > 1 && forms[match.form].cut == 0 else { return false }
    // Endings one sound apart prove nothing: "Grafan" is a misheard Grafana.
    var row = [Int](repeating: 0, count: SoundKey.longest + 1)
    return SoundKey(word).distance(to: SoundKey(term), limit: 2, row: &row) == nil
  }

  private func closestMatch(_ span: Span) -> Match? {
    var best: Match?
    var row = [Int](repeating: 0, count: SoundKey.longest + 1)
    for (stem, ending) in span.readings where ending != "s" {
      let key = SoundKey(String(stem))
      guard key.isComplete, key.count < SoundKey.longest, let counts = Closeness.counts(near: key.count)
      else { continue }
      let withoutLast = ending.isEmpty && endsLikeAnEnding(stem) ? SoundKey(String(stem.dropLast())) : nil
      for count in counts {
        for sounding in soundings[span.range.count][count] {
          guard let distance = Closeness.distance(key, sounding.key, row: &row),
            distance < best?.distance ?? 1
          else { continue }
          let form = forms[sounding.form]
          guard form.endings.contains(ending), span.mayBe(form, of: terms[form.term])
          else { continue }
          // "deploye" is deploy with an ending that `Ending` does not have, so the ending would be lost.
          if let withoutLast, let shorter = Closeness.distance(withoutLast, sounding.key, row: &row),
            shorter < distance
          {
            continue
          }
          best = Match(form: sounding.form, ending: ending, distance: distance)
        }
      }
    }
    return best
  }

  private func endsLikeAnEnding(_ word: Substring) -> Bool {
    word.last.map { $0.isNumber || "aeiouyąęós".contains($0) } ?? false
  }

  private func candidate(
    _ span: Span, _ form: Form, _ ending: String, at place: Range<String.Index>,
    distance: Double = 0, objections: [Correction.Objection] = [], isWritten: Bool = false
  ) -> Correction.Candidate {
    Correction.Candidate(
      words: span.range, range: place,
      replacement: isWritten ? nil : written(form, ending: ending, in: span), distance: distance,
      objections: objections)
  }

  private func written(_ form: Form, ending: String, in span: Span) -> String {
    let term = terms[form.term]
    var stem = String(term.text.dropLast(form.cut))
    if term.isPlain, span.first.startsSentence, span.first.original.first?.isUppercase == true {
      stem = stem.prefix(1).uppercased() + stem.dropFirst()
    }
    guard let vowel = ending.first else { return stem }
    let lastTwo = term.text.suffix(2)
    if lastTwo.count == 2, lastTwo.allSatisfy(\.isUppercase) {
      return ending == "s" ? stem + "s" : stem + "-" + ending
    }
    if form.cut == 0, term.text.hasSuffix("e") || Ending.endsWithVowelY(term.text),
      "aeiouyąęó".contains(vowel)
    {
      return stem + "'" + ending
    }
    return stem + ending
  }
}
