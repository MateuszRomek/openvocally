/// Small words that show what language a sentence is in and what a word after them can be.
enum FunctionWords {
  /// A misheard term does not start or end with one of these.
  static let edges: Set<String> = [
    "a", "i", "o", "u", "w", "z", "we", "ze", "na", "do", "od", "po", "za", "to", "że", "bo", "co", "nie",
    "by", "ja", "ty", "my", "ten", "ta", "te", "tu", "the", "an", "in", "on", "of", "is", "it", "at", "or",
    "and", "for", "be", "as", "us", "you", "if", "so", "no",
  ]

  static func contains(_ word: String) -> Bool {
    edges.contains(word) || polish.contains(word) || english.contains(word) || pronouns.contains(word)
      || helpers.contains(word) || beforeName.contains(word)
  }

  /// Whether an English word after `word` is a verb: `we type script lines`, `they will open vocally`.
  static func precedesVerb(_ word: Word) -> Bool {
    // "Can web socket messages wait?" asks about a name.
    pronouns.contains(word.lower) || !word.startsSentence && helpers.contains(word.lower)
  }

  private static let pronouns: Set<String> = ["i", "you", "we", "they", "he", "she", "who", "lets", "please"]
  private static let helpers: Set<String> = [
    "can", "could", "will", "would", "shall", "should", "may", "might", "must", "dont", "doesnt", "didnt",
    "cant", "cannot", "couldnt", "wont", "wouldnt", "shouldnt",
  ]

  /// After one of these `use state` is a name. Not `of` or `in`: `the terms of use state that`.
  static let beforeName: Set<String> = [
    "a", "an", "the", "this", "another", "each", "every", "my", "your", "our", "their", "with", "from",
    "inside", "via",
  ]

  static func isPolish(_ sentence: some Sequence<Word>) -> Bool { polishLead(in: sentence) > 0 }

  /// How many more Polish small words than English ones a sentence has. At 0 its language is unknown.
  static func polishLead(in sentence: some Sequence<Word>) -> Int {
    var polishWords = 0
    var englishWords = 0
    for word in sentence {
      if polish.contains(word.lower) || word.lower.contains(where: polishLetters.contains) {
        polishWords += 1
      } else if english.contains(word.lower) {
        englishWords += 1
      }
    }
    return polishWords - englishWords
  }

  private static let polishLetters: Set<Character> = ["ą", "ć", "ę", "ł", "ń", "ó", "ś", "ź", "ż"]

  /// None of these is also an English word, so `do`, `to`, `on`, `by`, `a` and `i` are missing.
  private static let polish: Set<String> = [
    "w", "z", "ze", "na", "od", "za", "nie", "jest", "tu", "tam", "tego", "tej", "ten", "ta", "te", "tym",
    "co", "czy", "jak", "ale", "bo", "albo", "lub", "oraz", "dla", "przez", "przy", "po", "pod", "nad",
    "bez", "mi", "mnie", "mamy", "masz", "ma", "sam", "tylko", "jeszcze", "teraz", "potem", "tak", "daj",
    "zobacz", "ustaw", "dodaj", "zostaw", "u", "o", "ja", "ty", "ich", "jej", "jego", "nam", "wam",
  ]
  private static let english: Set<String> = [
    "the", "is", "are", "was", "were", "and", "of", "in", "for", "it", "this", "that", "you", "they", "he",
    "she", "with", "from", "at", "or", "if", "not", "have", "has", "had", "be", "been", "can", "will",
    "would", "should", "could", "my", "your", "our", "their", "there", "here", "what", "when", "which",
    "just", "all", "some", "an", "as", "but", "so", "then", "than", "about", "into", "we",
  ]
}
