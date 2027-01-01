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
                  sample, on: stage, loudness: PillStageRig.loudness, thumbnail: Self.thumbnail,
                  reduceMotion: look.reduceMotion, increasedContrast: look.contrast)
              }
            }
          }
        }
        .padding(8)
        .background(.background)
        let window = PillStageRig.window(sheet, appearance: look.appearance)
        try await Task.sleep(for: .milliseconds(700))
        try Self.write(PillStageRig.capture(window), "states-\(group.name)-\(look.name)")
        window.close()
      }
    }
  }

  static func shots(_ count: Int) -> PillEvent {
    .captures((0..<count).map { CaptureItem(fileName: "\($0)", source: "Safari") })
  }

  static let script: [(name: String, event: PillEvent)] = [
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
    let player = PillStageRig.Player()
    let window = PillStageRig.window(player.view(reduceMotion: reduceMotion), appearance: .aqua)
    try await Task.sleep(for: .milliseconds(300))
    for (name, event) in Self.script {
      player.send(event)
      let frames = try await Self.record(player, in: window, count: 16)
      try Self.write(Self.sheet(frames), "motion\(reduceMotion ? "-reduced" : "")-\(name)")
      try await Task.sleep(for: .milliseconds(200))
    }
    window.close()
  }

  @Test func interruptions() async throws {
    let player = PillStageRig.Player()
    let window = PillStageRig.window(player.view(reduceMotion: false), appearance: .aqua)
    try await Task.sleep(for: .milliseconds(300))
    var frames: [Frame] = []
    let press = PillEvent.dictation(.starting(.pushToTalk))
    for event in [press, .dictation(.idle), press, .dictation(.complete), press] {
      player.send(event)
      frames += try await Self.record(player, in: window, count: 4)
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
    let window = PillStageRig.window(pill, appearance: .darkAqua)
    try await Task.sleep(for: .milliseconds(300))
    let clock = ContinuousClock()
    let began = clock.now
    var frames: [Frame] = []
    for (index, reading) in readings[start...].prefix(60).enumerated() {
      meter.hear(reading)
      try await Task.sleep(until: began.advanced(by: .milliseconds(50 * (index + 1))))
      if index % 2 == 1 {
        frames.append(((clock.now - began) / .milliseconds(1), try PillStageRig.capture(window)))
      }
    }
    window.close()
    try Self.write(Self.sheet(frames, columns: 10, width: 130), "voice-real-speech")
  }

  /// From the release to the end of the check, one frame per 50 ms.
  @Test(arguments: [PillStageRig.loudness, 0]) func release(loudness: Float) async throws {
    let player = PillStageRig.Player()
    player.meter.hear(loudness)
    let stage = PillStageRig.PlayerStage(player: player, stage: .notch).frame(
      width: 130, height: 84, alignment: .top
    )
    .clipped().environment(player.meter).environment(\.reduceMotionOverride, false)
    let window = PillStageRig.window(stage, appearance: .aqua)
    for event in [PillTests.press, PillTests.recording] { player.send(event) }
    try await Task.sleep(for: .milliseconds(700))
    let clock = ContinuousClock()
    let released = clock.now
    var frames: [Frame] = [(0, try PillStageRig.capture(window))]
    player.send(.dictation(.transcribing))
    for index in 1...40 {
      if index == 31 { player.send(.dictation(.complete)) }
      try await Task.sleep(until: released.advanced(by: .milliseconds(50 * index)))
      player.wait(.milliseconds(50))
      if let sweep = PillWindowTests.VoiceWaitTests.sweep(in: window) { Self.freeze(sweep) }
      frames.append(((clock.now - released) / .milliseconds(1), try PillStageRig.capture(window)))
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

  static let thumbnail = NSImage(size: CGSize(width: 92, height: 60), flipped: false) { rect in
    NSColor.systemTeal.setFill()
    rect.fill()
    NSColor.white.setFill()
    rect.insetBy(dx: 16, dy: 12).fill()
    return true
  }

  typealias Frame = (at: Double, image: NSBitmapImageRep)

  static func record(_ player: PillStageRig.Player, in window: NSWindow, count: Int) async throws -> [Frame] {
    let clock = ContinuousClock()
    let start = clock.now
    var frames: [Frame] = []
    for index in 0..<count {
      try await Task.sleep(until: start.advanced(by: .milliseconds(30 * index)))
      player.wait(.milliseconds(30))
      frames.append(((clock.now - start) / .milliseconds(1), try PillStageRig.capture(window)))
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

  static func write(_ image: NSBitmapImageRep, _ name: String) throws {
    let folder = URL(
      filePath: ProcessInfo.processInfo.environment["PILL_SHOTS"] ?? NSTemporaryDirectory(),
      directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let data = try #require(image.representation(using: .png, properties: [:]))
    try data.write(to: folder.appending(path: name + ".png"))
  }
}

#if FEATURE_LEARN_FROM_EDITS
  extension PillShots {
    @Test func offers() async throws {
      for look in Self.looks {
        let preview = HStack(alignment: .top, spacing: 8) {
          WordOfferPreview(reduceMotion: look.reduceMotion, increasedContrast: look.contrast)
          VStack(spacing: 6) {
            ForEach(PillSample.offers) { sample in
              PillPreview(
                sample, on: .notch, reduceMotion: look.reduceMotion, increasedContrast: look.contrast)
            }
          }
        }
        .padding(8)
        .background(.background)
        let window = PillStageRig.window(preview, appearance: look.appearance)
        try await Task.sleep(for: .milliseconds(700))
        try Self.write(PillStageRig.capture(window), "offers-\(look.name)")
        window.close()
      }
    }

    /// The running offer about every 30 ms: in, typing, back, added, and out or under a dictation.
    @Test(arguments: [false, true]) func offerMotion(reduceMotion: Bool) async throws {
      var editing = WordOffer(heard: "ikeji", word: "Ikei")
      let offered = editing
      editing.step = .editing
      var added = offered
      added.step = .added
      let suffix = reduceMotion ? "-reduced" : ""

      let player = PillStageRig.Player()
      let pill = PillStageRig.window(player.view(reduceMotion: reduceMotion), appearance: .aqua)
      try await Task.sleep(for: .milliseconds(300))
      let steps: [(String, PillEvent)] = [
        ("1-in", .offer(offered)), ("2-typing", .offer(editing)), ("3-back", .offer(offered)),
        ("4-added", .offer(added)), ("5-out", .offer(nil)), ("6-in", .offer(offered)),
        ("7-press", .dictation(.starting(.pushToTalk))),
      ]
      for (name, event) in steps {
        player.send(event)
        let frames = try await Self.record(player, in: pill, count: 16)
        try Self.write(Self.sheet(frames), "offer-pill\(suffix)-\(name)")
      }
      pill.close()

      let model = CapsuleModel()
      let view = WordCapsuleView(model: model).environment(\.reduceMotionOverride, reduceMotion)
        .background(.white)
      let capsule = PillStageRig.window(view, appearance: .aqua)
      var frames: [Frame] = []
      for (offer, isShown) in [
        (offered, false), (offered, true), (editing, true), (offered, true), (added, true), (added, false),
      ] {
        model.drawing = CapsuleDrawing(line: OfferLine(offer, in: .capsule), isShown: isShown)
        frames += try await Self.record(player, in: capsule, count: 16)
      }
      capsule.close()
      let sheet = try Self.sheet(frames, columns: 4, width: WordCapsuleView.canvas.width)
      try Self.write(sheet, "offer-word\(suffix)")
    }
  }
#endif
