#if FEATURE_CAPTURE
  import CoreGraphics
  import Testing

  @testable import DictationCore

  struct CaptureSourceNameTests {
    private let windows = [
      CaptureWindow(id: 7, frame: CGRect(x: 0, y: 0, width: 400, height: 300), app: "Safari"),
      CaptureWindow(id: 9, frame: CGRect(x: 0, y: 0, width: 1000, height: 800), app: "Xcode"),
    ]
    private func display(_ id: CGDirectDisplayID) -> String? { id == 1 ? "Studio Display" : nil }

    @Test func aWindowIsNamedByItsApp() {
      #expect(CaptureSelection.Target.window(9).sourceName(windows: windows, displayName: display) == "Xcode")
      #expect(CaptureSelection.Target.window(3).sourceName(windows: windows, displayName: display) == nil)
    }

    @Test func aDisplayIsNamedByItsLocalizedName() {
      #expect(
        CaptureSelection.Target.display(1).sourceName(windows: windows, displayName: display)
          == "Studio Display")
    }

    @Test func anAreaIsNamedByTheFrontmostAppCoveringMostOfIt() {
      let inSafari = CaptureSelection.Target.area(CGRect(x: 10, y: 10, width: 300, height: 200), display: 1)
      #expect(inSafari.sourceName(windows: windows, displayName: display) == "Safari")
      let mostlyXcode = CaptureSelection.Target.area(
        CGRect(x: 300, y: 0, width: 400, height: 300), display: 1)
      #expect(mostlyXcode.sourceName(windows: windows, displayName: display) == "Xcode")
    }

    @Test func anAreaNoAppCoversHalfOfHasNoName() {
      let mostlyDesktop = CaptureSelection.Target.area(
        CGRect(x: 800, y: 600, width: 400, height: 400), display: 1)
      #expect(mostlyDesktop.sourceName(windows: windows, displayName: display) == nil)
      let empty = CaptureSelection.Target.area(CGRect(x: 0, y: 0, width: 100, height: 100), display: 1)
      #expect(empty.sourceName(windows: [], displayName: display) == nil)
    }
  }
#endif
