import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit

// Captures the windows with the numbers in argv[2...] together, such as a window and its popover,
// to the PNG at argv[1]. Other windows over them stay out of the picture. Exits 1 when it can't.
let arguments = Array(CommandLine.arguments.dropFirst())
let numbers = Set(arguments.dropFirst().compactMap { UInt32($0) })
let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
let windows = content.windows.filter { numbers.contains($0.windowID) }
let area = windows.map(\.frame).reduce(CGRect.null) { $0.union($1) }
guard let output = arguments.first, windows.count == numbers.count,
  let display = content.displays.first(where: { $0.frame.intersects(area) })
else { exit(1) }
let filter = SCContentFilter(display: display, including: windows)
let configuration = SCStreamConfiguration()
let visible = area.insetBy(dx: -20, dy: -20).intersection(display.frame)
configuration.sourceRect = visible.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
configuration.width = Int(visible.width * CGFloat(filter.pointPixelScale))
configuration.height = Int(visible.height * CGFloat(filter.pointPixelScale))
configuration.showsCursor = false
configuration.backgroundColor = .clear
guard
  let image = try? await SCScreenshotManager.captureImage(
    contentFilter: filter, configuration: configuration) as CGImage,
  let destination = CGImageDestinationCreateWithURL(
    URL(filePath: output) as CFURL, "public.png" as CFString, 1, nil)
else { exit(1) }
CGImageDestinationAddImage(destination, image, nil)
exit(CGImageDestinationFinalize(destination) ? 0 : 1)
