#if FEATURE_CAPTURE
  import CoreGraphics
  import Testing

  @testable import DesignSystem

  struct CaptureRowTests {
    @Test func aCaptionNamesTheSourceOrFallsBackToTheKind() {
      #expect(CaptureTileStyle.caption(number: 2, source: "Xcode", isVideo: false, width: 150) == "2 · Xcode")
      #expect(
        CaptureTileStyle.caption(number: 1, source: nil, isVideo: false, width: 150) == "1 · Screenshot")
      #expect(CaptureTileStyle.caption(number: 3, source: nil, isVideo: true, width: 150) == "3 · Recording")
    }

    @Test func aNarrowTileShowsOnlyItsNumber() {
      #expect(CaptureTileStyle.caption(number: 4, source: "Xcode", isVideo: false, width: 64) == "4")
    }

    @Test func tileWidthKeepsTheAspectWithinBounds() {
      #expect(CaptureTileStyle.width(aspect: 1.5) == 144)
      #expect(CaptureTileStyle.width(aspect: 0.2) == 64)
      #expect(CaptureTileStyle.width(aspect: 5) == 267)
      #expect(CaptureTileStyle.width(aspect: nil) == 96 * 1.4)
    }

    @Test func theRowFadesOnlyTheEndsThatHideContent() {
      #expect(CaptureRowEdges(offset: 0, visibleWidth: 360, contentWidth: 300) == CaptureRowEdges())
      #expect(
        CaptureRowEdges(offset: 0, visibleWidth: 360, contentWidth: 900) == CaptureRowEdges(trailing: true))
      #expect(
        CaptureRowEdges(offset: 200, visibleWidth: 360, contentWidth: 900)
          == CaptureRowEdges(leading: true, trailing: true))
      #expect(
        CaptureRowEdges(offset: 540, visibleWidth: 360, contentWidth: 900) == CaptureRowEdges(leading: true))
    }
  }
#endif
