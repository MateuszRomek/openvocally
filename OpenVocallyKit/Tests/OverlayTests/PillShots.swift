import AppKit
import DictationCore
import Foundation
import SwiftUI
import Testing

@testable import Overlay
@testable import OverlayCore

/// Not a check: draws the pill to PNG files without showing a window, when `PILL_SHOTS` names a
/// folder. `states-*` hold every state on every edge, `motion-*` the running view about every
/// 30 ms, `voice-*` the mark over 3 s of recorded speech.
@MainActor
@Suite(
  .enabled(
    if: ProcessInfo.processInfo.environment["PILL_SHOTS"] != nil,
    "Set PILL_SHOTS to a folder to draw the pill"), .serialized)
struct PillShots {
  static var groups: [(name: String, samples: [PillSample])] {
    [
      ("voice", PillSample.voice), ("video", PillSample.video), ("drop", PillSample.drop),
      ("notices", PillSample.notices),
    ]
  }

  static let looks: [(name: String, appearance: NSAppearance.Name, contrast: Bool, reduceMotion: Bool)] = [
    ("light", .aqua, false, false), ("dark", .darkAqua, false, false),
    ("contrast-light", .accessibilityHighContrastAqua, true, false),
    ("contrast-dark", .accessibilityHighContrastDarkAqua, true, false),
    ("reduce-motion", .aqua, false, true),
  ]

  @Test func states() async throws {
    for look in Self.looks {
      for group in Self.groups {
        let sheet = VStack(alignment: .leading, spacing: 6) {
          ForEach(group.samples) { sample in
            Text(sample.id)
            HStack(spacing: 6) {
              ForEach(PillStage.allCases, id: \.self) { stage in
                PillPreview(
                  sample, on: stage, loudness: Self.loudness, thumbnail: Self.thumbnail,
                  reduceMotion: look.reduceMotion, increasedContrast: look.contrast)
              }
            }
          }
        }
        .padding(8)
        .background(.background)
        let window = Self.window(sheet, appearance: look.appearance)
        try await Task.sleep(for: .milliseconds(700))
        try Self.write(Self.capture(window), "states-\(group.name)-\(look.name)")
        window.close()
      }
    }
  }

  static func shots(_ count: Int) -> NotchEvent {
    .captures((0..<count).map { CaptureTally.Item(fileName: "\($0)", source: "Safari") })
  }

  static let script: [(name: String, event: NotchEvent)] = [
    ("01-enter", .dictation(.starting(.pushToTalk))),
    ("02-recording", .dictation(.recording(.pushToTalk))),
    ("03-drop-leaves", shots(1)),
    ("04-number-up", shots(2)),
    ("05-list-opens", .hover(.drop)),
    ("06-row-removed", shots(1)),
    ("07-last-removed", shots(0)),
    ("08-video-picked", .video(.picked)),
    ("09-video-starts", .video(.started(firstFrameAt: .now))),
    ("10-hover", .hover(.pill)),
    ("11-trash", .video(.trashPressed)),
    ("12-keep", .video(.keepPressed)),
    ("13-stop", .video(.ended)),
    ("14-video-lands", shots(1)),
    ("15-transcribing", .dictation(.transcribing)),
    ("16-pasted", .dictation(.complete)),
    ("17-exit", .dictation(.idle)),
    ("18-enter-again", .dictation(.starting(.pushToTalk))),
    ("19-failed", .dictation(.failed(.noSpeech))),
    ("20-exit-wide", .dictation(.idle)),
    ("21-paste-prompt", .dictation(.awaitingManualPaste(until: .now().advanced(by: .seconds(60))))),
    ("22-prompt-pasted", .dictation(.complete)),
  ]

  @Test(arguments: [false, true]) func motion(reduceMotion: Bool) async throws {
    let player = Player()
    let window = Self.window(player.view(reduceMotion: reduceMotion), appearance: .aqua)
    try await Task.sleep(for: .milliseconds(300))
    for (name, event) in Self.script {
      player.send(event)
      let frames = try await Self.record(window, count: 16)
      try Self.write(Self.sheet(frames), "motion\(reduceMotion ? "-reduced" : "")-\(name)")
      try await Task.sleep(for: .milliseconds(200))
    }
    window.close()
  }

  @Test func interruptions() async throws {
    let player = Player()
    let window = Self.window(player.view(reduceMotion: false), appearance: .aqua)
    try await Task.sleep(for: .milliseconds(300))
    var frames: [Frame] = []
    let press = NotchEvent.dictation(.starting(.pushToTalk))
    for event in [press, .dictation(.idle), press, .dictation(.complete), press] {
      player.send(event)
      frames += try await Self.record(window, count: 4)
    }
    window.close()
    try Self.write(Self.sheet(frames), "motion-interrupted")
  }

  @Test func voice() async throws {
    let speech = try VoiceLevelTests.speech()
    let start = max(0, try #require(VoiceLevelTests.voiced(speech).first) - 4)
    let readings = VoiceLevelTests.readings(VoiceLevelTests.adding(-60, to: speech))
    let meter = VoiceMeter()
    let stage = PillStage.bare
    let pill = stage.desktop
      .overlay(alignment: .top) {
        PillView(drawing: PillSample.recording.drawing, placement: stage.placement)
      }
      .frame(width: 130, height: 84, alignment: .top).clipped().environment(meter)
    let window = Self.window(pill, appearance: .darkAqua)
    try await Task.sleep(for: .milliseconds(300))
    let clock = ContinuousClock()
    let began = clock.now
    var frames: [Frame] = []
    for (index, reading) in readings[start...].prefix(60).enumerated() {
      meter.hear(reading)
      try await Task.sleep(until: began.advanced(by: .milliseconds(50 * (index + 1))))
      if index % 2 == 1 { frames.append(((clock.now - began) / .milliseconds(1), try Self.capture(window))) }
    }
    window.close()
    try Self.write(Self.sheet(frames, columns: 10, width: 130), "voice-real-speech")
  }

  /// From the release to the end of the check, one frame per 50 ms.
  @Test(arguments: [loudness, 0]) func release(loudness: Float) async throws {
    let player = Player()
    player.meter.hear(loudness)
    let stage = PlayerStage(player: player, stage: .notch).frame(width: 130, height: 84, alignment: .top)
      .clipped().environment(player.meter).environment(\.reduceMotionOverride, false)
    let window = Self.window(stage, appearance: .aqua)
    for event in [PillTests.press, PillTests.recording] { player.send(event) }
    try await Task.sleep(for: .milliseconds(700))
    let clock = ContinuousClock()
    let released = clock.now
    var frames: [Frame] = [(0, try Self.capture(window))]
    player.send(.dictation(.transcribing))
    for index in 1...40 {
      if index == 31 { player.send(.dictation(.complete)) }
      try await Task.sleep(until: released.advanced(by: .milliseconds(50 * index)))
      if let sweep = PillWindowTests.VoiceWaitTests.sweep(in: window) { Self.freeze(sweep) }
      frames.append(((clock.now - released) / .milliseconds(1), try Self.capture(window)))
    }
    window.close()
    try Self.write(
      Self.sheet(frames, columns: 8, width: 130), "release-to-check\(loudness > 0 ? "" : "-silent")")
  }

  /// A capture draws a layer without its animations, so this gives it the values they have now.
  static func freeze(_ sweep: VoiceSweepView) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for bar in sweep.bars {
      guard let shown = bar.presentation() else { continue }
      bar.bounds = shown.bounds
      bar.opacity = shown.opacity
      bar.shadowOpacity = shown.shadowOpacity
    }
    CATransaction.commit()
  }

  nonisolated static let loudness: Float = 0.9

  static let thumbnail = NSImage(size: CGSize(width: 92, height: 60), flipped: false) { rect in
    NSColor.systemTeal.setFill()
    rect.fill()
    NSColor.white.setFill()
    rect.insetBy(dx: 16, dy: 12).fill()
    return true
  }

  @MainActor @Observable final class Player {
    private(set) var drawing = PillDrawing.hidden
    let meter = VoiceMeter()
    private var core = NotchCore()

    init() {
      _ = core.send(.displays(withMenuBar: [DisplayID(rawValue: 0)]), at: .now())
      _ = core.send(.pointer(movedOnto: DisplayID(rawValue: 0)), at: .now())
    }

    func send(_ event: NotchEvent) {
      guard let frame = core.send(event, at: .now()).frames[DisplayID(rawValue: 0)] else { return }
      drawing = PillDrawing(frame, after: drawing)
    }

    func view(reduceMotion: Bool) -> some View {
      meter.hear(PillShots.loudness)
      return HStack(spacing: 4) {
        ForEach(PillStage.allCases, id: \.self) { PlayerStage(player: self, stage: $0) }
      }
      .environment(meter)
      .environment(\.reduceMotionOverride, reduceMotion)
    }
  }

  struct PlayerStage: View {
    let player: Player
    let stage: PillStage

    var body: some View {
      stage.desktop
        .overlay(alignment: .top) { PillView(drawing: player.drawing, placement: stage.placement) }
        .frame(width: 300, height: 156, alignment: .top)
        .clipped()
    }
  }

  typealias Frame = (at: Double, image: NSBitmapImageRep)

  static func record(_ window: NSWindow, count: Int) async throws -> [Frame] {
    let clock = ContinuousClock()
    let start = clock.now
    var frames: [Frame] = []
    for index in 0..<count {
      try await Task.sleep(until: start.advanced(by: .milliseconds(30 * index)))
      frames.append(((clock.now - start) / .milliseconds(1), try capture(window)))
    }
    return frames
  }

  static func sheet(_ frames: [Frame], columns: Int = 2, width: CGFloat = 908) throws -> NSBitmapImageRep {
    let grid = LazyVGrid(columns: Array(repeating: GridItem(.fixed(width)), count: columns), spacing: 4) {
      ForEach(frames.indices, id: \.self) { index in
        Image(nsImage: image(frames[index].image)).overlay(alignment: .bottomLeading) {
          Text("\(Int(frames[index].at)) ms").foregroundStyle(.red)
        }
      }
    }
    let renderer = ImageRenderer(content: grid)
    return NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
  }

  static func image(_ rep: NSBitmapImageRep) -> NSImage {
    let image = NSImage(size: rep.size)
    image.addRepresentation(rep)
    return image
  }

  /// Past every display, so nothing shows on screen.
  static func window(_ view: some View, appearance: NSAppearance.Name) -> NSWindow {
    let hosting = NSHostingView(rootView: view)
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: hosting.fittingSize),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: appearance)
    window.contentView = hosting
    window.orderBack(nil)
    return window
  }

  static func capture(_ window: NSWindow) throws -> NSBitmapImageRep {
    let view = try #require(window.contentView)
    view.layoutSubtreeIfNeeded()
    let size = view.bounds.size
    let image = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    image.size = size
    view.cacheDisplay(in: view.bounds, to: image)
    return image
  }

  static func write(_ image: NSBitmapImageRep, _ name: String) throws {
    let folder = URL(
      filePath: ProcessInfo.processInfo.environment["PILL_SHOTS"] ?? NSTemporaryDirectory(),
      directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let data = try #require(image.representation(using: .png, properties: [:]))
    try data.write(to: folder.appending(path: name + ".png"))
  }
}
