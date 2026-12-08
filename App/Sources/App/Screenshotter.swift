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
    struct Shot: Sendable {
      let image: CGImage
      /// Where the image sits on screen, in global top-left points.
      let frame: CGRect
    }

    enum Failure: Error {
      case targetGone
      case encodingFailed
    }

    /// `excluding` lists window numbers to leave out on top of this app's own windows, such as
    /// the overlay panels.
    @concurrent static func take(_ selection: CaptureSelection, excluding: [Int]) async throws -> Shot {
      let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
      let pid = ProcessInfo.processInfo.processIdentifier
      let excluded = Set(excluding.map(CGWindowID.init))
      let own = content.windows.filter {
        excluded.contains($0.windowID) || $0.owningApplication?.processID == pid
      }
      let configuration = SCStreamConfiguration()
      configuration.showsCursor = false
      configuration.captureResolution = .best

      let filter: SCContentFilter
      let frame: CGRect
      switch selection.target {
      case .window(let id):
        guard let window = content.windows.first(where: { $0.windowID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(desktopIndependentWindow: window)
        frame = window.frame
      case .display(let id):
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(display: display, excludingWindows: own)
        frame = display.frame
      case .area(let rect, let id):
        guard let display = content.displays.first(where: { $0.displayID == id }) else {
          throw Failure.targetGone
        }
        filter = SCContentFilter(display: display, excludingWindows: own)
        frame = rect.intersection(display.frame)
        configuration.sourceRect = frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
      }
      let scale = CGFloat(filter.pointPixelScale)
      configuration.width = Int((frame.width * scale).rounded())
      configuration.height = Int((frame.height * scale).rounded())
      let image = try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: configuration)
      return Shot(image: image, frame: frame)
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
