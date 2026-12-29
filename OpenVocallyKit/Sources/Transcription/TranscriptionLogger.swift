import Foundation
import os

let transcriptionLogger = Logger(subsystem: "com.openvocally.app", category: "transcription")

/// Logs why an engine call failed, unless it was cancelled, and returns the error to throw.
func engineFailure(_ error: any Error, engine: String, operation: String) -> TranscriptionError {
  if error is CancellationError || Task.isCancelled { return .cancelled }
  transcriptionLogger.error(
    "\(engine, privacy: .public) \(operation, privacy: .public) failed: \(error.localizedDescription, privacy: .private)"
  )
  return .engineFailed
}
