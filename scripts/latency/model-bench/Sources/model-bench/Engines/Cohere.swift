import Foundation
import Models
import Transcription

/// What every Cohere strategy shares, loaded once per model.
struct CohereModel: WholeBufferTranscriber {
  let transcriber: CohereTranscriber

  static func load(_ variant: CohereVariant, from location: URL) async throws -> CohereModel {
    CohereModel(transcriber: try await CohereTranscriber.load(variant, modelDirectory: location))
  }

  var engine: any Transcriber { transcriber }

  func transcribeAll(_ samples: [Float]) async throws -> String {
    try await transcriber.transcribe(samples)
  }
}
