import Foundation
import Testing

@testable import Models

struct ModelFactsTests {
  @Test(arguments: [
    (ModelID.parakeetV3, 25), (.parakeetUltra, 25), (.whisperTurbo, 99), (.cohereNano, 14), (.cohereFull, 14),
  ])
  func `a model knows as many languages as its model card lists`(model: ModelID, count: Int) throws {
    let languages = try languages(of: model)
    #expect(languages.count == count)
    #expect(Set(languages.map(\.identifier)).count == count)
  }

  @Test(arguments: [ModelID.parakeetV3, .whisperTurbo, .cohereFull], ["en", "pl"])
  func `every language has its own name`(model: ModelID, user: String) throws {
    let names = try languages(of: model).map { language in
      let name = Locale(identifier: user).localizedString(forIdentifier: language.identifier)
      return try #require(name.flatMap { $0 == language.identifier ? nil : $0 }, "\(language.identifier)")
    }
    #expect(Set(names).count == names.count)
  }

  @Test func `Whisper knows Javanese`() throws {
    let names = try languages(of: .whisperTurbo).map {
      Locale(identifier: "en").localizedString(forIdentifier: $0.identifier)
    }
    #expect(names.contains("Javanese"))
  }

  @Test(arguments: ModelID.allCases)
  func `the app has the logo of every model's maker`(model: ModelID) throws {
    struct Contents: Decodable {
      struct Image: Decodable { let filename: String? }
      let images: [Image]
    }
    let repository = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../..")
    let set = repository.appending(
      path: "App/Resources/Assets.xcassets/Makers/\(model.maker.logo).imageset", directoryHint: .isDirectory)
    let contents = try JSONDecoder().decode(
      Contents.self, from: Data(contentsOf: set.appending(path: "Contents.json")))
    let files = contents.images.compactMap(\.filename)
    #expect(!files.isEmpty)
    for file in files {
      #expect(FileManager.default.fileExists(atPath: set.appending(path: file).path))
    }
  }

  private func languages(of model: ModelID) throws -> [Locale] {
    guard case .hosted(let hosted) = model.provider else {
      throw CocoaError(.featureUnsupported)
    }
    return hosted.engine.languages
  }
}
