#if FEATURE_CAPTURE
  import Foundation
  import OverlayCore
  import Testing

  @testable import Overlay

  struct CapturePillTests {
    @Test func recordingVideoOutranksTheCaptures() {
      let start = Date(timeIntervalSince1970: 0)
      let items = [
        CaptureTally.Item(fileName: "a.png"), CaptureTally.Item(fileName: "b.mp4", video: .seconds(3)),
      ]
      #expect(CaptureTally.empty.shown == nil)
      #expect(CaptureTally(items: items).shown == .captures(items))
      #expect(CaptureTally(items: items, videoStartedAt: start).shown == .recording(since: start))
    }

    @MainActor @Test func hidingThePillForgetsTheHover() {
      let pill = CapturePillPanel(remove: { _ in }, stop: {}, discard: {})
      pill.update(CaptureTally(items: [CaptureTally.Item(fileName: "a.png")]))
      pill.model.hovering = true
      pill.update(.empty)
      #expect(!pill.model.hovering)
    }

    @MainActor @Test func aRecordingBetweenCapturesForgetsTheHover() {
      let pill = CapturePillPanel(remove: { _ in }, stop: {}, discard: {})
      let shot = CaptureTally.Item(fileName: "a.png")
      pill.update(CaptureTally(items: [shot]))
      pill.model.hovering = true
      pill.update(CaptureTally(items: [shot], videoStartedAt: .now))
      pill.update(CaptureTally(items: [shot]))
      #expect(!pill.model.hovering)
    }
  }
#endif
