import AppKit
import DictationCore
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// The real host and its real panels, on displays far outside the desktop, so nothing shows on
  /// screen.
  @MainActor @Suite(.serialized) struct PillHostTests {
    @MainActor final class Desk {
      var displays: [OverlayDisplay]
      var pointer: CGPoint
      var isPressed = false
      let host: PillHost

      init(reduceMotion: Bool? = false, separateSpaces: Bool = true) {
        _ = NSApplication.shared
        let displays = [Desk.notch, Desk.island, Desk.bare]
        self.displays = displays
        pointer = Desk.centre(of: displays[0])
        weak var desk: Desk?
        host = PillHost(
          displays: { desk?.displays ?? displays },
          pointer: { desk?.pointer ?? Desk.centre(of: displays[0]) },
          isPressed: { desk?.isPressed ?? false }, reduceMotion: reduceMotion,
          separateSpaces: separateSpaces)
        desk = self
        host.prewarm()
      }

      /// Panels left open would go on drawing under the tests that follow.
      deinit {
        MainActor.assumeIsolated { for window in host.windows.values { window.close() } }
      }

      static let notch = display(1, x: -40_000, housing: CGSize(width: 185, height: 32))
      static let island = display(2, x: -38_000, housing: CGSize(width: 70, height: 47.5))
      static let bare = display(3, x: -36_000, housing: nil)

      static func display(_ id: CGDirectDisplayID, x: CGFloat, housing: CGSize?) -> OverlayDisplay {
        let frame = CGRect(x: x, y: -40_000, width: 1512, height: 982)
        let menuBar = housing?.height ?? 24
        var screen = ScreenGeometry(
          frame: frame,
          visibleFrame: CGRect(x: x, y: -40_000, width: 1512, height: frame.height - menuBar))
        if let housing {
          let side = CGRect(x: 0, y: 0, width: (frame.width - housing.width) / 2, height: housing.height)
          screen.safeAreaTop = housing.height
          screen.auxiliaryTopLeft = side
          screen.auxiliaryTopRight = side
        }
        return OverlayDisplay(id: id, screen: screen)
      }

      static func centre(of display: OverlayDisplay) -> CGPoint {
        CGPoint(x: display.screen.frame.midX, y: display.screen.frame.midY)
      }

      /// Whether a display's shapes are where its scene leaves them once nothing moves.
      func isAtRest(on display: OverlayDisplay) throws -> Bool {
        let placement = PillPlacement(
          display.screen, fallbackMenuBarHeight: OverlayMetrics.menuBarFallbackHeight)
        let drawing = try #require(host.drawings[display.id])
        return host.shapes[display.id] == PillShapes(PillPose(resting: drawing), placement: placement)
      }

      func point(at display: OverlayDisplay) { pointer = Self.centre(of: display) }

      /// How many pixels of a display's panel are visible, without the one that keeps it unoccluded.
      func drawnPixels(on display: OverlayDisplay) throws -> Int {
        let window = try #require(host.windows[display.id])
        let image = try PillStageRig.capture(window)
        let bytes = UnsafeBufferPointer(
          start: try #require(image.bitmapData), count: image.bytesPerRow * image.pixelsHigh)
        return stride(from: 3, to: bytes.count, by: 4).count { bytes[$0] > 5 }
      }
    }

    static let press = DictationPhase.starting(.pushToTalk)
    static let recording = DictationPhase.recording(.pushToTalk)

    @Test func `every display has one ordered-in panel at its top edge that cannot take focus`() throws {
      let desk = Desk()
      #expect(Set(desk.host.windows.keys) == [1, 2, 3])
      for display in desk.displays {
        let panel = try #require(desk.host.windows[display.id])
        #expect(panel.frame.size == OverlayMetrics.pillCanvas)
        #expect(panel.frame.maxY == display.screen.frame.maxY)
        #expect(panel.frame.midX == display.screen.frame.midX)
        #expect(panel.isVisible)
        #expect(panel.alphaValue == 1)
        #expect(!panel.canBecomeKey && !panel.canBecomeMain)
        #expect(panel.ignoresMouseEvents)
        #expect(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
      }
    }

    @Test(arguments: [false, true])
    func `hidden draws nothing on any display, before and after a dictation`(reduceMotion: Bool) async throws
    {
      let desk = Desk(reduceMotion: reduceMotion)
      for display in desk.displays { #expect(try desk.drawnPixels(on: display) == 0) }
      for display in desk.displays {
        desk.point(at: display)
        PillStageRig.atRest { desk.host.show(Self.press) }
        #expect(try desk.drawnPixels(on: display) > 0)
        desk.host.show(.idle)
        try await PillStageRig.until("nothing is drawn") { try desk.drawnPixels(on: display) == 0 }
      }
    }

    @Test(arguments: [false, true])
    func `a press is drawn when show returns`(reduceMotion: Bool) throws {
      let desk = Desk(reduceMotion: reduceMotion)
      let panel = try #require(desk.host.windows[1])
      let before = Self.layers(in: panel)
      desk.host.show(Self.press)
      #expect(Self.layers(in: panel) > before)
      #expect(panel.contentView?.needsLayout == false)
      #expect(panel.viewsNeedDisplay == false)
      // With motion the first frame is still behind the edge.
      if reduceMotion { #expect(try desk.drawnPixels(on: Desk.notch) > 0) }
    }

    static func layers(in panel: NSPanel) -> Int {
      func count(_ layer: CALayer) -> Int { (layer.sublayers ?? []).reduce(1) { $0 + count($1) } }
      return panel.contentView?.layer.map(count) ?? 0
    }

    @Test func `the pill moves with the pointer, and the display it left lets it go`() async throws {
      let desk = Desk()
      desk.host.show(Self.recording)
      #expect(desk.host.drawnDisplays == [1])
      desk.point(at: Desk.bare)
      try await PillStageRig.until("the pill has moved") { desk.host.drawnDisplays != [1] }
      #expect(desk.host.drawnDisplays == [3])
      #expect(desk.host.shownPanel?.display == 3)
      #expect(desk.host.drawings[1]?.content == .voice(.leaving, nil))
      #expect(desk.host.drawings[3]?.isInstant == true)
      #expect(desk.host.drawings[2] == .hidden)
    }

    @Test func `a display that goes away takes its panel along, and the pill moves`() throws {
      let desk = Desk()
      desk.point(at: Desk.bare)
      desk.host.show(Self.recording)
      desk.displays = [Desk.notch]
      desk.point(at: Desk.notch)
      NotificationCenter.default.post(
        name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(Set(desk.host.windows.keys) == [1])
      desk.host.show(.transcribing)
      #expect(desk.host.drawnDisplays == [1])
    }

    @Test func `without separate Spaces only the primary display shows the pill`() {
      let desk = Desk(separateSpaces: false)
      desk.point(at: Desk.bare)
      desk.host.show(Self.recording)
      #expect(desk.host.drawnDisplays.isEmpty)
      desk.point(at: Desk.notch)
      desk.host.show(.transcribing)
      #expect(desk.host.drawnDisplays == [1])
    }

    @Test func `the meter is heard only while recording, and each recording starts silent`() {
      let desk = Desk()
      func hear() -> Double {
        desk.host.meter(loudness: 0.8)
        return desk.host.voiceLevel
      }
      #expect(hear() == 0)
      desk.host.show(Self.press)
      #expect(hear() == 0)
      desk.host.show(Self.recording)
      #expect(desk.host.voiceLevel == 0)
      #expect(abs(hear() - 0.8) < 0.001)
      desk.host.show(.transcribing)
      #expect(hear() == 0)
      desk.host.show(.idle)
      #expect(hear() == 0)
    }

    @Test func `a quiet level reaches the core and turns a video's voice into its clock`() async throws {
      let desk = Desk()
      desk.host.show(try #require(PillSample.video.first))
      #expect(desk.host.drawings[1]?.scene.video?.face == .voice)
      desk.host.meter(loudness: 0)
      #expect(desk.host.drawings[1]?.scene.video?.face == .voice)
      try await Task.sleep(for: PillCore.silenceDelay + .milliseconds(50))
      desk.host.meter(loudness: 0)
      #expect(desk.host.drawings[1]?.scene.video?.face == .clock)
      desk.host.meter(loudness: 1)
      #expect(desk.host.drawings[1]?.scene.video?.face == .voice)
    }

    @Test func `nothing waits on time while idle`() async throws {
      let desk = Desk()
      #expect(!desk.host.isWaiting)
      desk.host.show(Self.press)
      #expect(desk.host.isWaiting)
      try await PillStageRig.until("the wait is named") { desk.host.drawings[1]?.content == .connecting }
      desk.host.show(.idle)
      #expect(!desk.host.isWaiting)
    }

    @Test func `each display draws from its own last frame`() {
      let desk = Desk()
      desk.host.show(PillSample.drop[1])
      desk.host.show(.idle)
      #expect(desk.host.drawings[1]?.captures.count == 6)
      desk.point(at: Desk.bare)
      desk.host.show(Self.press)
      #expect(desk.host.drawings[3]?.captures.isEmpty == true)
      #expect(desk.host.drawings[1]?.captures.count == 6)
    }
  }
}
