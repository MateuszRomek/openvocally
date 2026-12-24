import AppKit
import DesignSystem
import SwiftUI
import Testing

@testable import Overlay
@testable import OverlayCore

/// Suites that draw in windows. They run side by side, so no test may count on the main actor being on
/// time: wait for a condition with `PillStageRig.until`. Inside a suite one test runs at a time, which
/// keeps the number of open windows small.
@Suite enum PillWindowTests {}

extension PillWindowTests {
  /// The pill and the drop halfway through a move, where what they hold must still fit.
  @MainActor @Suite(.serialized) struct PillFitTests {
    struct Ink {
      var columns: ClosedRange<Int>?
      var brightest = 0.0
      var middle = CGPoint.zero
    }

    /// The light pixels inside `area`, measured from the pill's top centre.
    static func ink(
      _ drawing: PillDrawing, _ pose: PillPose, on stage: PillStage = .bare, in area: CGRect
    ) throws -> Ink {
      let placement = stage.placement
      let canvas = PillCanvas(
        drawing: drawing, pose: pose, placement: placement, thumbnails: [:], isStill: false, crossfade: nil,
        increasedContrast: false, hoveredRow: nil, actions: PillActions())
      let meter = VoiceMeter()
      meter.hear(0.8)
      let renderer = ImageRenderer(content: canvas.environment(meter).environment(\.colorScheme, .dark))
      let pixels = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
      let middle = OverlayMetrics.pillCanvas.width / 2
      let top = placement.top(emerged: pose.emerged)
      var ink = Ink()
      var weight = 0.0
      for x in Int(area.minX.rounded(.up))..<Int(area.maxX) {
        for y in Int(area.minY.rounded(.up))..<Int(area.maxY) {
          let color = pixels.colorAt(x: x + Int(middle), y: y + Int(top))?.usingColorSpace(.deviceRGB)
          guard let color, case let light = color.brightnessComponent * color.alphaComponent, light > 0.3
          else { continue }
          ink.brightest = max(ink.brightest, light)
          ink.columns = min(x, ink.columns?.lowerBound ?? x)...max(x, ink.columns?.upperBound ?? x)
          ink.middle.x += (Double(x) + 0.5) * light
          ink.middle.y += (Double(y) + 0.5) * light
          weight += light
        }
      }
      if weight > 0 { ink.middle = CGPoint(x: ink.middle.x / weight, y: ink.middle.y / weight) }
      return ink
    }

    static func pose(_ drawing: PillDrawing, width: CGFloat? = nil, emerged: CGFloat = 1) -> PillPose {
      PillPose(
        emerged: emerged, width: width ?? drawing.width, dropOut: drawing.scene.drop == nil ? 0 : 1,
        dropSize: drawing.dropSize)
    }

    static let failed = [PillTests.recording, .dictation(.failed(.noSpeech))]

    @Test func `a notice is gone before a narrowing pill reaches it`() throws {
      let shown = PillTests.drawing(Self.failed)
      let left = PillTests.drawing(Self.failed + [.dictation(.idle)])
      #expect(try Self.ink(shown, Self.pose(shown), in: Self.pose(shown).pill).brightest > 0.9)
      for missing in stride(from: 32.0, to: shown.width - 36, by: 12) {
        let pose = Self.pose(left, width: shown.width - missing, emerged: 0.95)
        #expect(try Self.ink(left, pose, in: pose.pill).columns == nil)
      }
    }

    static let leaving = [
      [PillTests.recording, .dictation(.complete), .dictation(.idle)],
      failed + [.dictation(.idle)],
      [PillTests.recording, .dictation(.failed(.aborted))],
    ]

    @Test(arguments: PillStage.allCases)
    func `what a leaving pill holds is gone before the housing cuts it`(stage: PillStage) throws {
      let placement = stage.placement
      #expect(placement.top(emerged: placement.clear) == placement.origin)
      for events in Self.leaving {
        let left = PillTests.drawing(events)
        let width = PillTests.drawing(events.dropLast()).width
        func ink(emerged: CGFloat) throws -> Ink {
          let pose = Self.pose(left, width: width, emerged: emerged).fitted(to: placement)
          return try Self.ink(left, pose, on: stage, in: pose.pill)
        }
        #expect(!left.isShown)
        #expect(try ink(emerged: 1).columns != nil)
        for share in [1, 0.8] {
          #expect(try ink(emerged: placement.clear * share).columns == nil)
        }
      }
    }

    @Test(arguments: [36.0, 44, 50, 58, 79])
    func `the voice fits the pill at every width and is opaque at once`(width: CGFloat) throws {
      let drawing = PillTests.drawing([PillTests.press])
      let pose = Self.pose(drawing, width: width)
      let ink = try Self.ink(drawing, pose, in: pose.pill)
      let columns = try #require(ink.columns)
      #expect(CGFloat(columns.lowerBound) >= -width / 2 + 5)
      #expect(CGFloat(columns.upperBound) <= width / 2 - 5)
      #expect(ink.brightest > 0.9)
    }

    @Test(arguments: [
      CGSize(width: 36, height: 36), CGSize(width: 38, height: 37), CGSize(width: 40, height: 38),
    ])
    func `the number sits in the middle of the drop at every size`(size: CGSize) throws {
      let drawing = PillTests.drawing([PillTests.recording, PillTests.shots(2)])
      var pose = Self.pose(drawing)
      pose.dropSize = size
      let ink = try Self.ink(drawing, pose, in: pose.drop)
      #expect(abs(ink.middle.x - pose.drop.midX) < 1.5)
      #expect(abs(ink.middle.y - pose.drop.midY) < 1.5)
    }

    @Test func `the number is gone before the list has room for its rows`() throws {
      let drawing = PillTests.drawing([PillTests.recording, PillTests.shots(2)])
      var pose = Self.pose(drawing)
      pose.dropSize = CGSize(width: 44, height: 40)
      #expect(try Self.ink(drawing, pose, in: pose.drop).columns == nil)
    }

    @Test func `a press during the exit shows the voice at full opacity in its first frame`() async throws {
      // The content is dimmed after 2 pt of the exit, and after 20 the edge cuts the voice. A busy
      // machine can draw no frame in between, so another attempt follows.
      try await PillStageRig.until("a press came during the exit") {
        let player = PillStageRig.Player()
        let window = PillStageRig.window(player.view(reduceMotion: false), appearance: .darkAqua)
        defer { window.close() }
        PillStageRig.atRest {
          for event in Self.failed { player.send(event) }
          window.contentView?.layoutSubtreeIfNeeded()
        }
        let rest = try #require(player.shapes[.notch]?.pill).maxY
        player.send(.dictation(.idle))
        var left = 0.0
        try await PillStageRig.until("the exit is under way") {
          left = rest - (player.shapes[.notch]?.pill?.maxY ?? 0)
          return left >= 2
        }
        guard left < 20 else { return false }
        player.send(PillTests.press)
        let voice = try Self.litVoice(PillStageRig.capture(window))
        #expect(voice.rows >= 3)
        #expect(voice.brightest > 0.9)
        return true
      }
    }

    /// The brightest pixel under the simulated notch, wherever the pill is by then, 0 without a voice.
    /// One of the three middle bars is always solid white, so this is the voice's opacity. The desktop
    /// must be dark.
    static func brightestVoice(_ image: NSBitmapImageRep) -> Double { litVoice(image).brightest }

    /// `rows` counts the pixel rows that show any of the voice.
    static func litVoice(_ image: NSBitmapImageRep) -> (brightest: Double, rows: Int) {
      let scale = image.pixelsWide / Int(image.size.width)
      let notch = Int(OverlayMetrics.notchSimulated.height)
      var brightest = 0.0
      var rows = 0
      for y in ((notch + 1) * scale)..<((notch + 44) * scale) {
        let row = ((142 * scale)..<(158 * scale)).compactMap { x in
          image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB)?.brightnessComponent
        }.max()
        guard let row, row > 0.3 else { continue }
        brightest = max(brightest, row)
        rows += 1
      }
      return (brightest, rows)
    }

    @Test func `a list that scrolls shows a good part of its next row`() {
      let four = CaptureDropList.size(rows: 4).height
      #expect(CaptureDropList.size(rows: 5).height >= four + 16)
      #expect(CaptureDropList.size(rows: 9) == CaptureDropList.size(rows: 5))
    }
  }
}
