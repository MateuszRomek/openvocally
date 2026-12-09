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

  @Test func `a full display keeps its edge a hairline inside the bezel`() {
    let r = CaptureScrim.ringRect(around: display, in: display, ringWidth: width, margin: 1)
    #expect(r == display.insetBy(dx: 3, dy: 3))
  }

  @Test func `the mode chip names the bound key`() {
    #expect(CaptureModeChip(edge: .screenshot, next: "Video", key: "⌥S").hint == "⌥S Video")
    #expect(CaptureModeChip(edge: .video, next: "Off", key: "⌥S").hint == "⌥S Off")
  }

  @Test func `the mode chip says Next without a bound key`() {
    #expect(CaptureModeChip(edge: .screenshot, next: "Video").hint == "Next: Video")
  }

  private let chip = CGSize(width: 60, height: 22)

  @Test func `an area chip sits outside the dragged corner`() {
    let area = CGRect(x: 100, y: 100, width: 200, height: 100)
    let origin = CaptureScrim.chipOrigin(chip, at: CGPoint(x: 300, y: 200), of: area, in: display)
    #expect(origin == CGPoint(x: 308, y: 208))
  }

  @Test func `an area chip flips inside when the display would clip it`() {
    let area = CGRect(x: 700, y: 600, width: 300, height: 200)
    let origin = CaptureScrim.chipOrigin(chip, at: CGPoint(x: 1000, y: 800), of: area, in: display)
    #expect(origin == CGPoint(x: 932, y: 770))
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
