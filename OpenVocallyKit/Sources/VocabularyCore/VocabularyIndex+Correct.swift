extension VocabularyIndex {
  /// Finds what in `text` may be a term written another way.
  public func correction(of text: String) -> Correction {
    guard !isEmpty else { return Correction(of: text, candidates: []) }
    let words = Word.words(in: text)
    var candidates: [Correction.Candidate] = []
    for first in words.indices where !words[first].isGluedBefore {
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
        letters += words[last].lower
        // "in post-processing" is not InPost.
        if words[last].isGluedAfter || last > first && words[last].gap == .hyphen { continue }
        let span = Span(
          words: words, range: first..<(last + 1), letters: letters, breaks: breaks, hasDot: hasDot)
        let sameLetters = candidatesWithSameLetters(span)
        candidates += sameLetters
        // One without objections already wins these words.
        if !hasDot, sameLetters.last.map({ !$0.objections.isEmpty }) ?? true,
          let close = closestCandidate(span)
        {
          candidates.append(close)
        }
      }
    }
    return Correction(of: text, candidates: candidates)
  }

  /// Neighboring words read as one.
  private struct Span {
    let words: [Word]
    let range: Range<Int>
    let letters: String
    let breaks: Set<Int>
    let hasDot: Bool

    var isSplit: Bool { range.count > 1 }
    var first: Word { words[range.lowerBound] }
    var last: Word { words[range.upperBound - 1] }

    /// The letters as a stem and an ending, shortest ending first. An ending is never a word.
    var readings: [(stem: Substring, ending: String)] {
      (0...Ending.longest).compactMap { length in
        guard length < letters.count, length == 0 || length < last.lower.count else { return nil }
        let stem = letters.dropLast(length)
        let ending = String(letters.suffix(length))
        return Ending.all.contains(ending) && Ending.fits(ending, after: stem) ? (stem, ending) : nil
      }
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
        if !span.isSplit, span.first.original.hasPrefix(term.text.dropLast(form.cut)) {
          return found + [candidate(span, form, ending, isWritten: true)]
        }
        if span.isSplit, !span.breaks.isSubset(of: form.breaks), span.hasDot || span.letters.count < 5 {
          continue
        }
        let objections = term.always ? [] : objections(to: form, ending: ending, in: span)
        found.append(candidate(span, form, ending, objections: objections))
        if objections.isEmpty { return found }
      }
    }
    return found
  }

  private func objections(to form: Form, ending: String, in span: Span) -> [Correction.Objection] {
    guard span.isSplit else {
      // "Github" is GitHub in another case, whatever the dictionary says about that case. "Rodos"
      // is not RODO with an ending.
      return ending.isEmpty && !form.isSpokenForm
        ? [Correction.Objection(span.first.lower)] : [Correction.Objection([span.first])]
    }
    return mayBeOrdinaryWords(span, form) ? [Correction.Objection(span.words[span.range])] : []
  }

  /// Whether a split term, such as `use state` for useState, would also read as ordinary words.
  private func mayBeOrdinaryWords(_ span: Span, _ form: Form) -> Bool {
    let term = terms[form.term]
    guard term.wordCount == 1 else { return false }
    // "roll back the change", "in post"
    if !form.isSpokenForm, term.isPlain || FunctionWords.edges.contains(span.first.lower) { return true }
    // English words in a Polish sentence are the term. In any other sentence they need a sign.
    if span.isCapitalizedName || FunctionWords.isPolish(span.sentence) { return false }
    // "the tail scale": nothing in Tailscale says that it is two words.
    guard span.breaks.isSubset(of: form.breaks) else { return true }
    guard !span.first.startsSentence else { return term.isCamelCase }
    let previous = span.words[span.range.lowerBound - 1]
    return term.isCamelCase
      ? !FunctionWords.beforeName.contains(previous.lower) : FunctionWords.precedesVerb(previous)
  }

  private func closestCandidate(_ span: Span) -> Correction.Candidate? {
    if span.isSplit,
      FunctionWords.edges.contains(span.first.lower) || FunctionWords.edges.contains(span.last.lower)
    {
      return nil
    }
    var best: (form: Form, ending: String, distance: Double)?
    var row = [Int](repeating: 0, count: SoundKey.longest + 1)
    for (stem, ending) in span.readings where ending != "s" {
      let key = SoundKey(String(stem))
      guard key.count < SoundKey.longest, let counts = Closeness.counts(near: key.count) else { continue }
      for count in counts {
        for sounding in formsBySoundCount[count] {
          guard let distance = Closeness.distance(key, sounding.key, row: &row),
            distance < best?.distance ?? 1
          else { continue }
          let form = forms[sounding.form]
          let words = max(terms[form.term].wordCount, form.breaks.count)
          guard form.endings.contains(ending), span.range.count <= words + 1 else { continue }
          best = (form, ending, distance)
        }
      }
    }
    guard let best else { return nil }
    var objections = [Correction.Objection(span.words[span.range])]
    // Linear and Szczygieł are ordinary words too, and the ordinary one may be what was said.
    let term = terms[best.form.term]
    if term.wordCount == 1, !term.isPlain { objections.append(Correction.Objection(term.text.lowercased())) }
    // The same sound in other letters still ranks after the same letters.
    return candidate(
      span, best.form, best.ending, distance: max(0.001, best.distance), objections: objections)
  }

  private func candidate(
    _ span: Span, _ form: Form, _ ending: String, distance: Double = 0,
    objections: [Correction.Objection] = [], isWritten: Bool = false
  ) -> Correction.Candidate {
    Correction.Candidate(
      words: span.range, range: span.first.range.lowerBound..<span.last.range.upperBound,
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
    if form.cut == 0, term.text.hasSuffix("e"), "aeiouyąęó".contains(vowel) { return stem + "'" + ending }
    return stem + ending
  }
}
