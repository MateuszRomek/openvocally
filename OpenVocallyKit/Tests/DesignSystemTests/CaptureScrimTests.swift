#if FEATURE_CAPTURE
  import CoreGraphics
  import Testing

  @testable import DesignSystem

  private let display = CGRect(x: 0, y: 0, width: 1000, height: 800)
  private let width: CGFloat = 4

  private func ring(_ highlight: CGRect) -> CGRect? {
    CaptureScrim.ringRect(around: highlight, in: display, ringWidth: width)
  }

  @Test func `a window in the middle keeps its ring outside`() {
    let window = CGRect(x: 100, y: 100, width: 300, height: 200)
    #expect(ring(window) == window.insetBy(dx: -2, dy: -2))
  }

  @Test func `a full-width window keeps its ring inside the left and right edges`() {
    let r = ring(CGRect(x: 0, y: 100, width: 1000, height: 200))
    #expect(r == CGRect(x: 2, y: 98, width: 996, height: 204))
  }

  @Test func `a window touching the top and bottom keeps its ring inside them`() {
    let r = ring(CGRect(x: 100, y: 0, width: 300, height: 800))
    #expect(r == CGRect(x: 98, y: 2, width: 304, height: 796))
  }

  @Test func `a highlight of the whole display rings it from inside`() {
    #expect(ring(display) == display.insetBy(dx: 2, dy: 2))
  }

  @Test func `a highlight partly off the display rings only the visible part`() {
    let r = ring(CGRect(x: -200, y: 600, width: 500, height: 400))
    #expect(r == CGRect(x: 2, y: 598, width: 300, height: 200))
  }

  @Test func `a highlight off the left edge draws no ring`() {
    #expect(ring(CGRect(x: -1500, y: 100, width: 300, height: 200)) == nil)
  }

  @Test func `a highlight off the top edge draws no ring`() {
    #expect(ring(CGRect(x: 100, y: -600, width: 300, height: 200)) == nil)
  }

  @Test func `a highlight off the right edge draws no ring`() {
    #expect(ring(CGRect(x: 1000, y: 100, width: 300, height: 200)) == nil)
  }

  @Test func `a highlight off the bottom edge draws no ring`() {
    #expect(ring(CGRect(x: 100, y: 800, width: 300, height: 200)) == nil)
  }
#endif
