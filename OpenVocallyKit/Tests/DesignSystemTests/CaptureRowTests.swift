#if FEATURE_CAPTURE
  import CoreGraphics
  import Testing

  @testable import DesignSystem

  struct CaptureRowTests {
    @Test func aCaptionNamesTheSourceOrFallsBackToTheKind() {
      #expect(CaptureCaption.tile(number: 2, source: "Xcode", isVideo: false, width: 150) == "2 · Xcode")
      #expect(
        CaptureCaption.tile(number: 1, source: nil, isVideo: false, width: 150) == "1 · Screenshot")
      #expect(CaptureCaption.tile(number: 3, source: nil, isVideo: true, width: 150) == "3 · Recording")
    }

    @Test func aNarrowTileShowsOnlyItsNumber() {
      #expect(CaptureCaption.tile(number: 4, source: "Xcode", isVideo: false, width: 64) == "4")
    }

    @Test func thePillRowNamesTheSourceOrAVideosLength() {
      #expect(CaptureCaption.detail(source: "Safari", video: nil) == "Safari")
      #expect(CaptureCaption.detail(source: nil, video: nil) == "Screenshot")
      #expect(CaptureCaption.detail(source: "Safari", video: .seconds(42)) == "Recording · 0:42")
    }

    @Test func aVideosLengthCountsWholeSeconds() {
      #expect(CaptureCaption.length(.milliseconds(41_700)) == "0:41")
      #expect(CaptureCaption.length(.seconds(75)) == "1:15")
    }

    @Test func voiceOverReadsTheKindNumberSourceAndAMissingFile() {
      #expect(
        CaptureCaption.accessibilityLabel(number: 2, source: "Xcode", isVideo: false, missing: false)
          == "Screenshot 2, Xcode")
      #expect(
        CaptureCaption.accessibilityLabel(number: 3, source: nil, isVideo: true, missing: true)
          == "Recording 3, deleted")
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
