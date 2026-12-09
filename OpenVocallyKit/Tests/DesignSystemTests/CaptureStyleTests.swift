#if FEATURE_CAPTURE
  import CoreGraphics
  import Testing

  @testable import DesignSystem

  @Test func `chip sizes are whole points`() {
    #expect(CaptureChipText.size(CGSize(width: 1439.6, height: 900.2)) == "1440×900")
  }

  @Test func `a window chip names its app only when known`() {
    let size = CGSize(width: 800, height: 600)
    #expect(CaptureChipText.window(size, app: "Safari") == "Safari · 800×600")
    #expect(CaptureChipText.window(size, app: nil) == "800×600")
    #expect(CaptureChipText.window(size, app: "") == "800×600")
  }

  @Test func `an area chip reads Too small under the pick size`() {
    let size = CGSize(width: 3, height: 2)
    #expect(CaptureChipText.area(size, tooSmall: true) == "Too small")
    #expect(CaptureChipText.area(size, tooSmall: false) == "3×2")
    #expect(CaptureChipText.display(CGSize(width: 1512, height: 982)) == "Display · 1512×982")
    #expect(CaptureChipText.added(1) == "✓ Added")
    #expect(CaptureChipText.added(2) == "✓ 2 added")
  }

  private let display = CGRect(x: 0, y: 0, width: 1000, height: 800)
  private let chip = CGSize(width: 100, height: 22)

  @Test func `a chip sits centred below its target`() {
    let origin = CaptureScrim.chipOrigin(
      chip, beside: CGRect(x: 100, y: 100, width: 300, height: 200), in: display)
    #expect(origin == CGPoint(x: 200, y: 308))
  }

  @Test func `a chip flips above a target at the display bottom`() {
    let origin = CaptureScrim.chipOrigin(
      chip, beside: CGRect(x: 100, y: 500, width: 300, height: 290), in: display)
    #expect(origin == CGPoint(x: 200, y: 470))
  }

  @Test func `a chip goes inside a target that fills the display height`() {
    let origin = CaptureScrim.chipOrigin(
      chip, beside: CGRect(x: 100, y: 0, width: 300, height: 800), in: display)
    #expect(origin == CGPoint(x: 200, y: 770))
  }

  @Test func `a chip stays inside the left and right edges`() {
    let left = CaptureScrim.chipOrigin(chip, beside: CGRect(x: 0, y: 100, width: 20, height: 20), in: display)
    let right = CaptureScrim.chipOrigin(
      chip, beside: CGRect(x: 980, y: 100, width: 20, height: 20), in: display)
    #expect(left.x == 8)
    #expect(right.x == 892)
  }

  @Test func `screenshot mode is a white edge with a hairline`() {
    let style = CaptureStyle.resolve(.screenshot, increasedContrast: false)
    #expect(style.dim == 0.35 && style.edgeOpacity == 0.95 && style.edgeWidth == 2)
    #expect(style.hairlineOpacity == 0.35 && style.hairlineWidth == 1)
    #expect(style.chipFill == 0.72 && style.chipBorderWidth == 0 && style.flashPeak == 0.25)
  }

  @Test func `video mode is an opaque red edge`() {
    let style = CaptureStyle.resolve(.video, increasedContrast: false)
    #expect(style.edge == .video && style.edgeOpacity == 1 && style.edgeWidth == 2)
  }

  @Test func `increase contrast thickens and darkens`() {
    for edge in [CaptureStyle.Edge.screenshot, .video] {
      let style = CaptureStyle.resolve(edge, increasedContrast: true)
      #expect(style.dim == 0.55 && style.edgeOpacity == 1 && style.edgeWidth == 3)
      #expect(style.hairlineOpacity == 0.7 && style.hairlineWidth == 1.5)
      #expect(style.chipFill == 1 && style.chipBorderWidth == 1 && style.chipBorderOpacity == 0.6)
      #expect(style.flashPeak == 0.4)
    }
  }

  @Test func `reduce transparency makes chips opaque`() {
    #expect(
      CaptureStyle.resolve(.screenshot, increasedContrast: false, reduceTransparency: true).chipFill == 1)
  }
#endif
