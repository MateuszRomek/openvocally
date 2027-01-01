#if FEATURE_LEARN_FROM_EDITS
  import Foundation
  import Testing
  import Vocabulary

  @testable import EditLearning

  /// The watch with the real rule and the dictionaries of macOS.
  @MainActor struct RetypedNameTests {
    /// The offers, as "heard > term", once the field was cleared and `next` was typed letter by letter.
    private func offers(_ pasted: String, next: String, stopsAtWords: Bool = true) async throws -> [String] {
      let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: folder) }
      let store = VocabularyStore(file: VocabularyFile(folder: folder))
      await store.load()
      var rig = try WatchRig.watching(pasted)
      try rig.read("")
      var texts = next.indices.map { String(next[...$0]) }
      texts.append("")
      var offers: [String] = []
      for text in texts {
        try rig.read(text)
        if stopsAtWords && text.last?.isLetter != true || text == next { rig.wait(.seconds(1)) }
        for case .judge(let judgement) in rig.effects {
          let words = await store.learnedWords(
            field: judgement.pasted.string, paste: judgement.paste, edited: judgement.edited.string)
          offers += words.map { "\(judgement.pasted.string[$0.range]) > \($0.term)" }
        }
        _ = rig.take()
      }
      return offers
    }

    @Test(arguments: [
      ("wersel", "Vercel"), ("open vokali", "OpenVocally"),
      ("git habem", "GitHubem"), ("dżej dablju ti", "JWT"),
    ])
    func `a misheard name that is cleared and typed again is offered`(
      pasted: String, name: String
    ) async throws {
      #expect(try await offers(pasted, next: name) == ["\(pasted) > \(name)"])
    }

    @Test(arguments: [
      ("wersel", "Dzięki"), ("wersel", "Czy Vercel działa"), ("wersel", "Wrzuć to na Vercel"),
      ("na wersel", "Wrzuć na Vercel"), ("na wersel", "Vercel działa"), ("na wersel", "Sprawdź Vercel"),
      ("usuń to wersel", "Dodaj to Vercel"), ("tak", "Tam"), ("ok", "Okej"), ("dobra", "Dobrze"),
      ("jutro", "Juto"), ("no to do jutra", "Do zobaczenia"), ("yes", "Yesterday"), ("thanks", "Thank you"),
      ("see you soon", "See you Monday"), ("dzięki Marek", "Dzięki Marku"), ("Kasia", "Basia"),
      ("już", "Jutro"), ("sure", "Surely"), ("open vokali", "Otwórz OpenVocally"),
    ])
    func `another message after a short one is not`(pasted: String, next: String) async throws {
      #expect(try await offers(pasted, next: next) == [])
    }

    @Test func `a next message may start with the name when it is typed without a stop there`() async throws {
      #expect(try await offers("wersel", next: "Vercel działa już", stopsAtWords: false) == [])
    }
  }
#endif
