import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Overlay
@testable import OverlayCore

@MainActor struct PillTests {
  static func drawings(_ events: NotchEvent...) -> [PillDrawing] {
    PillSample(id: "", events: events).drawings
  }

  static func drawing(_ events: [NotchEvent]) -> PillDrawing { PillSample(id: "", events: events).drawing }

  static let press = NotchEvent.dictation(.starting(.pushToTalk))
  static let recording = NotchEvent.dictation(.recording(.pushToTalk))
  static let filming = [recording, .video(.picked), .video(.started(firstFrameAt: .now))]

  static func shots(_ count: Int) -> NotchEvent {
    .captures((0..<count).map { CaptureTally.Item(fileName: "\($0)") })
  }

  @Test func `the width holds still through a whole video, the discard question included`() {
    let faces: [NotchEvent] = [
      .level(0), .level(1), .hover(.pill), .video(.trashPressed), .video(.keepPressed), Self.shots(1),
    ]
    let all = PillSample(
      id: "", events: Self.filming + faces + [.video(.ended), .dictation(.complete), .dictation(.idle)]
    ).drawings
    var widths: [CGFloat] = []
    for drawing in all where drawing.width != widths.last { widths.append(drawing.width) }
    #expect(widths == [79, 98, 79, 36])
    #expect(all.contains { $0.scene.video?.face == .discardQuestion })
  }

  @Test(arguments: PillSample.failures)
  func `every failure fits its pill on one line`(reason: DictationFailureReason) throws {
    try Self.expectOneLine(Self.drawing([Self.recording, .dictation(.failed(reason))]))
  }

  @Test func `the manual paste prompt fits its pill on one line`() throws {
    let deadline = HostTime.now().advanced(by: .seconds(10))
    try Self.expectOneLine(Self.drawing([Self.recording, .dictation(.awaitingManualPaste(until: deadline))]))
  }

  static func expectOneLine(_ drawing: PillDrawing) throws {
    guard case .notice(let activity) = drawing.content, case .alert(let alert) = activity.body else {
      Issue.record("expected a notice")
      return
    }
    let content = NSHostingView(rootView: PillNotice(activity: activity)).fittingSize
    let word = NSHostingView(rootView: PillWord(text: alert.message)).fittingSize
    let line = NSHostingView(rootView: PillWord(text: "Mg")).fittingSize.height
    #expect(word.height == line)
    #expect(content.width >= word.width)
    #expect(content.width + 2 * OverlayMetrics.pillInset <= drawing.width)
    #expect(content.height <= OverlayMetrics.pillHeight)
    #expect(drawing.width + 2 * OverlayMetrics.pillShadowRadius <= OverlayMetrics.pillCanvas.width)
  }

  /// Over a colour, because `ImageRenderer` can hand back an earlier image when a view draws nothing.
  static func drawnShare(_ drawing: PillDrawing, on stage: PillStage, reduceMotion: Bool) throws -> Double {
    let view = PillView(drawing: drawing, placement: stage.placement)
      .environment(VoiceMeter()).environment(\.reduceMotionOverride, reduceMotion)
      .background(Color(nsColor: .white))
    let pixels = NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: view).cgImage))
    var drawn = 0
    for x in 0..<pixels.pixelsWide {
      for y in 0..<pixels.pixelsHigh where (pixels.colorAt(x: x, y: y)?.brightnessComponent ?? 0) < 0.99 {
        drawn += 1
      }
    }
    return Double(drawn) / Double(pixels.pixelsWide * pixels.pixelsHigh)
  }

  @Test(arguments: PillStage.allCases, [false, true])
  func `hidden draws nothing and takes no click`(stage: PillStage, reduceMotion: Bool) throws {
    #expect(try Self.drawnShare(.hidden, on: stage, reduceMotion: reduceMotion) == 0)
    #expect(try Self.drawnShare(Self.drawing([Self.press]), on: stage, reduceMotion: reduceMotion) > 0)
    #expect(PillShapes(PillPose(resting: .hidden), placement: stage.placement) == .none)
  }

  @Test func `a key press answers in its first frame, also during the check`() throws {
    #expect(Self.drawing([Self.press]).answersAtOnce)
    let duringCheck = Self.drawing([Self.recording, .dictation(.complete), Self.press])
    #expect(duringCheck.motion == .content)
    #expect(duringCheck.answersAtOnce)
    #expect(!Self.drawing([Self.recording, .dictation(.complete)]).answersAtOnce)
  }

  @Test func `the pill leaves with what it held, but without the red`() {
    let left = Self.drawing(Self.filming + [Self.shots(2), .dictation(.failed(.aborted))])
    #expect(!left.isShown)
    #expect(left.content == .voice(.leaving, nil))
    #expect(left.captures.count == 2)
    #expect(left.width == OverlayMetrics.pillHeight)
    let checked = Self.drawing([Self.recording, .dictation(.complete), .dictation(.idle)])
    #expect(checked.content == .check)
  }

  @Test func `only a drop that just left shows its number without a roll`() {
    let all = Self.drawings(Self.recording, Self.shots(1), Self.shots(2), Self.shots(0), Self.shots(1))
    #expect(all.map(\.isNewDrop) == [false, true, false, false, true])
    #expect(all.map(\.captures.count) == [0, 1, 2, 2, 1])
  }

  @Test(arguments: PillStage.allCases)
  func `only the drawn shapes take the pointer, and the list is one with its drop`(stage: PillStage) throws {
    let closed = Self.drawing([Self.recording, Self.shots(3)])
    let open = Self.drawing([Self.recording, Self.shots(3), .hover(.drop)])
    let shapes = PillShapes(PillPose(resting: closed), placement: stage.placement)
    let pill = try #require(shapes.pill)
    let drop = try #require(shapes.drop)
    #expect(shapes.target(at: CGPoint(x: pill.midX, y: pill.midY)) == .pill)
    #expect(shapes.target(at: CGPoint(x: drop.midX, y: drop.midY)) == .drop)
    #expect(shapes.target(at: CGPoint(x: (pill.maxX + drop.minX) / 2, y: pill.midY)) == nil)
    #expect(shapes.target(at: CGPoint(x: pill.minX + 1, y: pill.minY + 1)) == nil)
    #expect(shapes.target(at: CGPoint(x: drop.maxX + 40, y: drop.midY)) == nil)
    let list = PillShapes(PillPose(resting: open), placement: stage.placement)
    #expect(list.target(at: CGPoint(x: drop.midX, y: drop.midY)) == .drop)
    #expect(list.target(at: CGPoint(x: drop.maxX + 40, y: drop.midY)) == .drop)
    let canvas = CGRect(origin: .zero, size: OverlayMetrics.pillCanvas)
    #expect(canvas.contains(try #require(list.drop)))
  }
}

struct VoiceTraceTests {
  static let start = Date(timeIntervalSinceReferenceDate: 0)

  static func run(
    _ trace: inout VoiceTrace, from: Double, for seconds: Double, level: Double,
    phase: VoiceMark.Phase = .listening
  ) {
    for frame in 0...Int(seconds * 60) {
      trace.advance(to: start.addingTimeInterval(from + Double(frame) / 60), level: level, phase: phase)
    }
  }

  @Test func `the voice is quick to rise, slow to fall and reaches the outer bars last`() {
    var trace = VoiceTrace()
    Self.run(&trace, from: 0, for: 0.1, level: 0)
    Self.run(&trace, from: 0.1, for: 0.05, level: 1)
    let rising = trace.reading.levels
    #expect(rising[0] > 0.3)
    #expect(rising == rising.sorted(by: >))
    Self.run(&trace, from: 0.15, for: 0.3, level: 1)
    #expect(trace.reading.levels[0] > 0.95)
    Self.run(&trace, from: 0.45, for: 0.05, level: 0)
    #expect(trace.reading.levels[0] > 0.8)
  }

  @Test func `transcribing stands still, and what comes after goes on from there`() {
    var trace = VoiceTrace()
    Self.run(&trace, from: 0, for: 0.3, level: 0.8)
    let held = trace.reading
    Self.run(&trace, from: 0.3, for: 1, level: 0, phase: .working)
    #expect(trace.reading == held)
    Self.run(&trace, from: 1.4, for: 0, level: 0)
    #expect(trace.reading == held)
    Self.run(&trace, from: 1.4, for: 0.1, level: 0)
    #expect(trace.reading.levels[0] < held.levels[0])
    #expect(trace.reading.levels[0] > 0.2)
  }

  @Test func `a mark that comes back starts at the level it finds`() {
    var trace = VoiceTrace()
    Self.run(&trace, from: 0, for: 0.3, level: 0)
    trace.advance(to: Self.start.addingTimeInterval(5), level: 0.7, phase: .listening)
    #expect(trace.reading.levels == Array(repeating: 0.7, count: 5))
  }

  /// Two displays draw at their own times and, while the pointer changes display, in other phases.
  @MainActor @Test func `marks that share a meter do not disturb each other`() {
    let meter = VoiceMeter()
    meter.hear(0.8)
    let alone = VoiceFollower()
    let first = VoiceFollower()
    let second = VoiceFollower()
    let dates = (0..<30).map { Self.start.addingTimeInterval(Double($0) / 60) }
    let expected = dates.map { alone.heights(meter, at: $0, phase: .listening) }
    let shared = dates.map { date in
      _ = second.heights(meter, at: date.addingTimeInterval(-0.004), phase: .leaving)
      return first.heights(meter, at: date, phase: .listening)
    }
    #expect(shared == expected)
  }
}
