#if FEATURE_CAPTURE
  import CoreGraphics
  import DictationCore
  import Foundation
  import ImageIO
  import ScreenCaptureKit
  import UniformTypeIdentifiers

  /// Takes one still of a capture overlay pick with ScreenCaptureKit, at the display's native
  /// pixels, without the cursor or any window of this app.
  enum Screenshotter {
    enum Failure: Error {
      case encodingFailed
    }

    /// `excluding` lists window numbers to leave out on top of this app's own windows, such as
    /// the overlay panels.
    @concurrent static func take(_ selection: CaptureSelection, excluding: [Int]) async throws -> CGImage {
      let excluded = Set(excluding.map(CGWindowID.init))
      let content = try await CaptureSource.content(for: selection.target, excluding: excluded)
      let (filter, frame, sourceRect) = try CaptureSource.resolve(
        selection.target, in: content, excluding: .windows(excluded))
      let configuration = SCStreamConfiguration()
      configuration.showsCursor = false
      configuration.captureResolution = .best
      if let sourceRect { configuration.sourceRect = sourceRect }
      let scale = CGFloat(filter.pointPixelScale)
      configuration.width = Int((frame.width * scale).rounded())
      configuration.height = Int((frame.height * scale).rounded())
      return try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: configuration)
    }

    @concurrent static func png(_ image: CGImage) async throws -> Data {
      let data = NSMutableData()
      guard
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
      else { throw Failure.encodingFailed }
      CGImageDestinationAddImage(destination, image, nil)
      guard CGImageDestinationFinalize(destination) else { throw Failure.encodingFailed }
      return data as Data
    }
  }
#endif
