import CoreML
import FluidAudio
import Foundation
import Models
import os

/// A Cohere Transcribe model running in this process through FluidAudio.
public struct CohereTranscriber: Sendable {
  /// Under about 0.6 s of quiet or noise the model writes "Yeah." or "Thank you.". Padded to a
  /// second it stays silent, and short words read the same.
  static let shortestInput = CohereAsrConfig.sampleRate

  private let pipeline = CoherePipeline()
  private let models: CoherePipeline.LoadedModels
  private let ping: Ping

  /// What keeps a variant ready while the user records.
  enum Ping {
    /// A second of silence through the whole model.
    case silence
    /// The model's files, read back into memory when macOS dropped them.
    case files
  }

  /// How FluidAudio loads a variant, and where its files sit in the model's install folder.
  struct Build {
    let model: CohereAsrConfig.Model
    let decoder: CoherePipeline.DecoderVariant
    let decoderUnits: MLComputeUnits
    let ping: Ping
    let folder: String
    let files: Set<String>
  }

  static func build(of variant: CohereVariant) -> Build {
    switch variant {
    case .nano:
      Build(
        model: .transcribe2Nano, decoder: .v5Int8,
        // The decoder runs one small step per token. On an M1 Pro `pl-short` took 305 ms from
        // release to text on the CPU and 333 ms on the Neural Engine.
        decoderUnits: .cpuOnly,
        ping: .silence,
        folder: "q8",
        files: [
          ModelNames.CohereTranscribe.encoderV3CompiledFile,
          ModelNames.CohereTranscribe.crossKVCompiledFile,
          ModelNames.CohereTranscribe.decoderCacheExternalV5Int8CompiledFile,
          ModelNames.CohereTranscribe.vocab,
        ])
    case .full:
      Build(
        model: .transcribe2, decoder: .v5,
        // `pl-short` took 1059 ms with the decoder on the CPU and 1491 ms on the Neural Engine.
        decoderUnits: .cpuOnly,
        // The Neural Engine of an M1 Pro can't run this encoder, so Core ML runs it on the CPU,
        // which has no clock to keep up. A pass takes a second and slowed the release it met.
        ping: .files,
        folder: "f16",
        files: [
          ModelNames.CohereTranscribe.encoderV3CompiledFile,
          ModelNames.CohereTranscribe.crossKVCompiledFile,
          ModelNames.CohereTranscribe.decoderCacheExternalV5CompiledFile,
          ModelNames.CohereTranscribe.vocab,
        ])
    }
  }

  /// Call it at launch, not on the first press. Core ML compiles the model on the first load, so
  /// callers must show a loading state.
  @concurrent
  public static func load(_ variant: CohereVariant, modelDirectory: URL) async throws(TranscriptionError)
    -> CohereTranscriber
  {
    let build = build(of: variant)
    let folder = modelDirectory.appending(path: build.folder, directoryHint: .isDirectory)
    // FluidAudio falls back to an older encoder when the pinned one is missing.
    let installed = build.files.allSatisfy {
      FileManager.default.fileExists(atPath: folder.appending(path: $0).path)
    }
    guard installed else { throw .modelNotInstalled }
    do {
      let models = try await CoherePipeline.loadModels(
        encoderDir: folder, decoderDir: folder, vocabDir: folder, model: build.model,
        decoderVariant: build.decoder, decoderComputeUnits: build.decoderUnits, wordTimestamps: false)
      try Task.checkCancellation()
      return CohereTranscriber(models: models, ping: build.ping)
    } catch {
      throw failure(error, operation: "model load")
    }
  }

  private init(models: CoherePipeline.LoadedModels, ping: Ping) {
    self.models = models
    self.ping = ping
  }

  /// Transcribes 16 kHz mono float samples. Callers run one transcription at a time.
  @concurrent
  public func transcribe(_ samples: [Float]) async throws(TranscriptionError) -> String {
    let result: CoherePipeline.TranscriptionResult
    do {
      result = try await pipeline.transcribeLong(
        audio: Self.padded(samples), models: models, language: nil, transcriptMode: .verbatim)
      try Task.checkCancellation()
    } catch {
      throw Self.failure(error, operation: "transcription")
    }
    if result.cappedWindows > 0 {
      transcriptionLogger.error(
        "Cohere ran out of tokens in \(result.cappedWindows, privacy: .public) windows; their last words are missing"
      )
    }
    let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { throw .noSpeech }
    return text
  }

  static func padded(_ samples: [Float]) -> [Float] {
    samples + repeatElement(0, count: max(0, shortestInput - samples.count))
  }

  /// For `.silence`, transcribes one second of silence and drops the output. The encoder keeps the
  /// Neural Engine clocked up. The decoder reads its weights back into memory: Core ML maps them
  /// from a cache file, and after macOS drops those pages the next decode took about 300 ms longer.
  @concurrent
  public func keepWarm() async {
    switch ping {
    case .silence: await transcribeSilence()
    case .files: MappedFiles.readAhead()
    }
  }

  private func transcribeSilence() async {
    do {
      _ = try await pipeline.transcribe(audio: Self.padded([]), models: models, language: nil)
    } catch {
      // The release cancels a ping that is still running.
      guard !Task.isCancelled else { return }
      transcriptionLogger.debug("Cohere keep-warm failed: \(error.localizedDescription, privacy: .private)")
    }
  }

  private static func failure(_ error: any Error, operation: String) -> TranscriptionError {
    if error is CancellationError || Task.isCancelled { return .cancelled }
    transcriptionLogger.error(
      "Cohere \(operation, privacy: .public) failed: \(error.localizedDescription, privacy: .private)")
    return .engineFailed
  }
}

extension CohereTranscriber: Transcriber {
  /// Decoding costs time per word, so a 70 s recording took 3 s at the release when it was
  /// transcribed whole and 0.3 s in pieces.
  public static let lookahead = Lookahead.pieces(
    shortest: 10 * CohereAsrConfig.sampleRate, longest: 15 * CohereAsrConfig.sampleRate)

  public var lookahead: Lookahead { Self.lookahead }
}
