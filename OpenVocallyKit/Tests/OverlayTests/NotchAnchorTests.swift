import Foundation
import Testing

@testable import Overlay

struct NotchAnchorTests {
  static let size = CGSize(width: 80, height: 24)

  @Test(arguments: [
    (NotchGeometryTests.notched, CGRect(x: 824, y: 1013, width: 80, height: 24)),
    (NotchGeometryTests.screen, CGRect(x: 730, y: 828, width: 80, height: 24)),
    (
      NotchGeometryTests.screen(width: 1512, height: 982, notch: 70, safeTop: 47.5),
      CGRect(x: 716, y: 862.5, width: 80, height: 24)
    ),
    (
      MenuBarPlacementTests.display(x: 1540, width: 1920, height: 1080, menuBar: 0),
      CGRect(x: 2460, y: 978, width: 80, height: 24)
    ),
  ])
  func `what hangs under the pill starts 4 below it`(screen: ScreenGeometry, expected: CGRect) throws {
    let placement = PillPlacement(screen, fallbackMenuBarHeight: 30)
    let frame = NotchAnchor(under: placement, top: screen.frame.maxY).frame(below: Self.size, gap: 4)
    #expect(frame == expected)
    let pill = try #require(placement.visiblePill(width: 98, emerged: 1))
    #expect(screen.frame.maxY - frame.maxY == pill.maxY + 4)
  }
}
