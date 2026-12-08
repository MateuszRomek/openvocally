#if FEATURE_CAPTURE
  import Foundation
  import Testing

  @testable import Overlay

  struct NotchAnchorTests {
    static let size = CGSize(width: 80, height: 24)

    static func frame(on screen: ScreenGeometry, fallback: CGFloat = 30) -> CGRect {
      let notch = NotchPlacement(screen, fallbackMenuBarHeight: fallback).notch
      return NotchAnchor(top: screen.frame.maxY, notch: notch).frame(below: size, gap: 4)
    }

    @Test func sitsUnderTheHardwareNotch() {
      #expect(Self.frame(on: NotchGeometryTests.notched) == CGRect(x: 824, y: 1057, width: 80, height: 24))
    }

    @Test func sitsUnderTheMenuBarWithoutANotch() {
      #expect(Self.frame(on: NotchGeometryTests.screen) == CGRect(x: 730, y: 872, width: 80, height: 24))
    }

    @Test func sitsUnderTheDrawnNotchWhenTheMenuBarAutoHides() {
      let screen = ScreenGeometry(
        frame: CGRect(x: 1540, y: 0, width: 1920, height: 1080),
        visibleFrame: CGRect(x: 1540, y: 0, width: 1920, height: 1080))
      #expect(Self.frame(on: screen) == CGRect(x: 2460, y: 1022, width: 80, height: 24))
    }
  }
#endif
