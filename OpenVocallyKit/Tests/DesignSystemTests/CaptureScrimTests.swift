import CoreGraphics
import Testing

@testable import DesignSystem

private let display = CGRect(x: 0, y: 0, width: 1000, height: 800)
private let width: CGFloat = 4

private func ring(_ area: CGRect) -> CGRect? {
  CaptureScrim.ringRect(around: area, in: display, ringWidth: width)
}

@Test func `an area in the middle keeps its ring outside`() {
  let area = CGRect(x: 100, y: 100, width: 300, height: 200)
  #expect(ring(area) == area.insetBy(dx: -2, dy: -2))
}

@Test func `a full-width area keeps its ring inside the left and right edges`() {
  let r = ring(CGRect(x: 0, y: 100, width: 1000, height: 200))
  #expect(r == CGRect(x: 2, y: 98, width: 996, height: 204))
}

@Test func `an area touching the top and bottom keeps its ring inside them`() {
  let r = ring(CGRect(x: 100, y: 0, width: 300, height: 800))
  #expect(r == CGRect(x: 98, y: 2, width: 304, height: 796))
}

@Test func `an area of the whole display rings it from inside`() {
  #expect(ring(display) == display.insetBy(dx: 2, dy: 2))
}

@Test func `an area partly off the display rings only the visible part`() {
  let r = ring(CGRect(x: -200, y: 600, width: 500, height: 400))
  #expect(r == CGRect(x: 2, y: 598, width: 300, height: 200))
}

@Test func `a full display keeps its edge a hairline inside the bezel`() {
  let r = CaptureScrim.ringRect(around: display, in: display, ringWidth: width, margin: 1)
  #expect(r == display.insetBy(dx: 3, dy: 3))
}

@Test func `an area off the left edge draws no ring`() {
  #expect(ring(CGRect(x: -1500, y: 100, width: 300, height: 200)) == nil)
}

@Test func `an area off the top edge draws no ring`() {
  #expect(ring(CGRect(x: 100, y: -600, width: 300, height: 200)) == nil)
}

@Test func `an area off the right edge draws no ring`() {
  #expect(ring(CGRect(x: 1000, y: 100, width: 300, height: 200)) == nil)
}

@Test func `an area off the bottom edge draws no ring`() {
  #expect(ring(CGRect(x: 100, y: 800, width: 300, height: 200)) == nil)
}
