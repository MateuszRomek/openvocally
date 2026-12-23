import CoreGraphics
import Testing

@testable import Overlay

struct PillPlacementTests {
  static let island = PillPlacement(
    NotchGeometryTests.screen(width: 1512, height: 982, notch: 70, safeTop: 47.5), fallbackMenuBarHeight: 24)
  static let notch = PillPlacement(NotchGeometryTests.notched, fallbackMenuBarHeight: 24)
  static let bare = PillPlacement(
    MenuBarPlacementTests.display(x: 1920, width: 1920, height: 1080, menuBar: 30), fallbackMenuBarHeight: 24)

  @Test func `a 185 by 32 notch cuts the pill until it rests 8 below`() {
    #expect(Self.notch.housing == .notch)
    #expect(Self.notch.midX == 864)
    #expect(Self.notch.hiddenTop == -6)
    #expect(Self.notch.visiblePill(width: 98, emerged: 0.5) == CGRect(x: -49, y: 32, width: 98, height: 21))
    #expect(Self.notch.visiblePill(width: 98, emerged: 1) == CGRect(x: -49, y: 40, width: 98, height: 36))
  }

  @Test func `a 70 wide island hides the whole pill behind it until it rests 8 below`() throws {
    #expect(Self.island.housing == .island)
    #expect(Self.island.midX == 756)
    let first = try #require(Self.island.visiblePill(width: 98, emerged: 0.0001))
    #expect(first.height == 36)
    #expect(first.minY >= 0 && first.maxY <= 47.5)
    #expect(first.minX >= -35 && first.maxX <= 35)
    #expect(first.width.rounded() == 36)
    #expect(Self.island.visiblePill(width: 98, emerged: 1) == CGRect(x: -49, y: 55.5, width: 98, height: 36))
  }

  @Test(arguments: [36, 79, 98, 260] as [CGFloat])
  func `no pill shows beside the island until it is clear of it`(width: CGFloat) throws {
    for step in 1...120 {
      let emerged = CGFloat(step) / 100
      let pill = try #require(Self.island.visiblePill(width: width, emerged: emerged))
      #expect(pill.width <= width)
      if pill.minY < Self.island.origin { #expect(pill.minX >= -35 && pill.maxX <= 35, "at \(emerged)") }
    }
  }

  @Test func `a spring that swings past hidden leaves the pill where it hides`() {
    #expect(Self.island.top(emerged: -0.1) == Self.island.hiddenTop)
  }

  @Test func `without a housing the pill comes from the top edge and rests 8 under the menu bar`() {
    #expect(Self.bare.housing == .none)
    #expect(Self.bare.midX == 2880)
    #expect(Self.bare.hiddenTop == -38)
    #expect(Self.bare.visiblePill(width: 98, emerged: 0.5) == CGRect(x: -49, y: 0, width: 98, height: 36))
    #expect(Self.bare.visiblePill(width: 98, emerged: 1) == CGRect(x: -49, y: 38, width: 98, height: 36))
  }

  @Test func `an auto-hidden menu bar still leaves room for itself`() {
    let screen = MenuBarPlacementTests.display(width: 1920, height: 1080, menuBar: 0)
    #expect(PillPlacement(screen, fallbackMenuBarHeight: 24).restingTop == 32)
  }

  @Test(arguments: [island, notch, bare])
  func `hidden draws nothing`(placement: PillPlacement) {
    #expect(placement.visiblePill(width: 98, emerged: 0) == nil)
    #expect(placement.visiblePill(width: 98, emerged: -0.1) == nil)
  }

  @Test(arguments: [(119, PillPlacement.Housing.island), (120, .notch)])
  func `a housing narrower than 120 is an island`(width: CGFloat, housing: PillPlacement.Housing) {
    let screen = NotchGeometryTests.screen(width: 1512, height: 982, notch: width)
    #expect(PillPlacement(screen, fallbackMenuBarHeight: 24).housing == housing)
  }
}
