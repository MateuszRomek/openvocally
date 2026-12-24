import Foundation
import Testing

@testable import Overlay

struct MenuBarPlacementTests {
  static func display(x: CGFloat = 0, width: CGFloat, height: CGFloat, menuBar: CGFloat) -> ScreenGeometry {
    ScreenGeometry(
      frame: CGRect(x: x, y: 0, width: width, height: height),
      visibleFrame: CGRect(x: x, y: 0, width: width, height: height - menuBar))
  }

  @Test func `the panel hangs from the top edge of its own display, centred on the pill`() {
    let right = Self.display(x: 1920, width: 3440, height: 1440, menuBar: 30)
    #expect(
      PillPlacement(right, fallbackMenuBarHeight: 24).panelFrame(on: right.frame)
        == CGRect(x: 3380, y: 1170, width: 520, height: 270))
    let notched = NotchGeometryTests.screen(width: 1512, height: 982, notch: 185, notchMidX: 700)
    #expect(
      PillPlacement(notched, fallbackMenuBarHeight: 24).panelFrame(on: notched.frame)
        == CGRect(x: 440, y: 712, width: 520, height: 270))
  }

  @Test func `the menu bar height is the gap above the visible frame, else the fallback`() {
    #expect(Self.display(width: 1920, height: 1080, menuBar: 30).menuBarHeight(fallback: 24) == 30)
    #expect(Self.display(width: 1920, height: 1080, menuBar: 0).menuBarHeight(fallback: 24) == 24)
  }

  @Test func `with separate Spaces every display has a menu bar`() {
    #expect(MenuBarPresence.displays([3, 1, 2], separateSpaces: true) == [3, 1, 2])
  }

  @Test func `without separate Spaces only the primary display has a menu bar`() {
    #expect(MenuBarPresence.displays([3, 1, 2], separateSpaces: false) == [3])
    #expect(MenuBarPresence.displays([Int](), separateSpaces: false) == [])
  }
}
