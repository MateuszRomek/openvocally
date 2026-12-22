import CoreGraphics
import Testing

@testable import DictationCore

struct CaptureSourceNameTests {
  private let windows = [
    CaptureWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 300), app: "Safari"),
    CaptureWindow(frame: CGRect(x: 0, y: 0, width: 1000, height: 800), app: "Xcode"),
  ]

  @Test func anAreaIsNamedByTheFrontmostAppCoveringMostOfIt() {
    let inSafari = CaptureSelection.Target(CGRect(x: 10, y: 10, width: 300, height: 200), display: 1)
    #expect(inSafari.sourceName(windows: windows) == "Safari")
    let mostlyXcode = CaptureSelection.Target(
      CGRect(x: 300, y: 0, width: 400, height: 300), display: 1)
    #expect(mostlyXcode.sourceName(windows: windows) == "Xcode")
  }

  @Test func anAreaNoAppCoversHalfOfHasNoName() {
    let mostlyDesktop = CaptureSelection.Target(
      CGRect(x: 800, y: 600, width: 400, height: 400), display: 1)
    #expect(mostlyDesktop.sourceName(windows: windows) == nil)
    let empty = CaptureSelection.Target(CGRect(x: 0, y: 0, width: 100, height: 100), display: 1)
    #expect(empty.sourceName(windows: []) == nil)
  }
}
