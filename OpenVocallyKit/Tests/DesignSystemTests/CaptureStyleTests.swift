import CoreGraphics
import Testing

@testable import DesignSystem

@Test func `an area chip reads whole points, or Too small under the pick size`() {
  #expect(
    CapturePointerLabel.text(for: CGSize(width: 1439.6, height: 900.2), tooSmall: false) == "1440×900")
  #expect(CapturePointerLabel.text(for: CGSize(width: 3, height: 2), tooSmall: true) == "Too small")
}

private let label = CGSize(width: 160, height: 28)
private let chip = CGSize(width: 60, height: 22)

private func frames(at x: CGFloat, _ y: CGFloat) -> (label: CGRect, chip: CGRect) {
  CapturePointerLabel.frames(
    label: label, chip: chip, at: CGPoint(x: x, y: y), in: CGSize(width: 1000, height: 800))
}

@Test func `the label sits below and right of the pointer with the chip under it`() {
  let f = frames(at: 500, 400)
  #expect(f.label.origin == CGPoint(x: 516, y: 418))
  #expect(f.chip.origin == CGPoint(x: 516, y: 450))
}

@Test func `the label flips to the other side at the right and bottom edges`() {
  let f = frames(at: 995, 795)
  #expect(f.label.origin == CGPoint(x: 819, y: 749))
  #expect(f.chip.origin == CGPoint(x: 919, y: 723))
}

@Test func `label and chip stay on the display and apart at every edge`() {
  let display = CGRect(x: 0, y: 0, width: 1000, height: 800)
  for x in stride(from: 0.0, through: 999, by: 27) {
    for y in stride(from: 0.0, through: 799, by: 17) {
      let f = frames(at: x, y)
      #expect(display.contains(f.label) && display.contains(f.chip))
      #expect(!f.label.intersects(f.chip) && !f.label.contains(CGPoint(x: x, y: y)))
    }
  }
}

@Test func `screenshot mode is a white edge with a hairline`() {
  let style = CaptureStyle.resolve(.screenshot, increasedContrast: false)
  #expect(style.dim == 0.35 && style.edgeOpacity == 0.95 && style.edgeWidth == 2)
  #expect(style.hairlineOpacity == 0.35 && style.hairlineWidth == 1)
  #expect(style.chipFill == 0.72 && style.chipBorderWidth == 0 && style.flashPeak == 0.25)
  #expect(style.hintOpacity == 0.7)
}

@Test func `video mode is an opaque red edge`() {
  let style = CaptureStyle.resolve(.video, increasedContrast: false)
  #expect(style.mode == .video && style.edgeOpacity == 1 && style.edgeWidth == 2)
}

@Test func `increase contrast thickens and darkens`() {
  for mode in [CaptureStyle.Mode.screenshot, .video] {
    let style = CaptureStyle.resolve(mode, increasedContrast: true)
    #expect(style.dim == 0.55 && style.edgeOpacity == 1 && style.edgeWidth == 3)
    #expect(style.hairlineOpacity == 0.7 && style.hairlineWidth == 1.5)
    #expect(style.chipFill == 1 && style.chipBorderWidth == 1 && style.chipBorderOpacity == 0.6)
    #expect(style.flashPeak == 0.4 && style.hintOpacity == 1)
  }
}

@Test func `reduce transparency makes chips opaque`() {
  #expect(
    CaptureStyle.resolve(.screenshot, increasedContrast: false, reduceTransparency: true).chipFill == 1)
}
