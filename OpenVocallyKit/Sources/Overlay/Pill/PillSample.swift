import CoreGraphics
import DictationCore
import Foundation
import OverlayCore

/// A state of the pill, reached through the events a real dictation sends. The Design Gallery and
/// the Debug harnesses show them, and each panel is warmed up with `recording`.
public struct PillSample: Identifiable, Sendable {
  public let id: String
  let events: [PillEvent]
  var hoveredRow: String?

  @MainActor var drawing: PillDrawing { drawings.last ?? .hidden }

  /// Every frame on the way to the state. A quiet second passes before each silent level.
  @MainActor var drawings: [PillDrawing] {
    var core = PillCore()
    var now = HostTime.now()
    var drawings: [PillDrawing] = []
    let display: CGDirectDisplayID = 0
    for event in [.displays(withMenuBar: [display]), .pointer(movedOnto: display)] + events {
      if event == .level(0) { now = now.advanced(by: .seconds(1)) }
      if event == .tick, let deadline = core.nextDeadline { now = deadline }
      guard let frame = core.send(event, at: now)[display] else { continue }
      drawings.append(PillDrawing(frame, after: drawings.last ?? .hidden))
    }
    return drawings
  }
}

extension PillSample {
  private static let press: [PillEvent] = [.dictation(.starting(.pushToTalk))]
  private static let records = press + [.dictation(.recording(.pushToTalk))]
  private static var filming: [PillEvent] {
    records + [.video(.picked), .video(.started(firstFrameAt: .now.addingTimeInterval(-83)))]
  }

  private static let captures: [CaptureItem] = [
    CaptureItem(fileName: "1", source: "Safari"),
    CaptureItem(fileName: "2", video: .seconds(42), source: "Xcode"),
    CaptureItem(fileName: "3", source: "Figma"),
    CaptureItem(fileName: "4", source: "Visual Studio Code"),
    CaptureItem(fileName: "5"),
    CaptureItem(fileName: "6", source: "Mail"),
  ]

  private static func holding(_ count: Int) -> PillEvent { .captures(Array(captures.prefix(count))) }

  static let recording = PillSample(id: "Recording", events: records)

  public static let voice: [PillSample] = [
    PillSample(id: "Hidden", events: []),
    recording,
    PillSample(id: "Connecting", events: press + [.tick]),
    PillSample(id: "Transcribing", events: records + [.dictation(.transcribing)]),
    PillSample(id: "Transcribing, long wait", events: records + [.dictation(.transcribing), .tick]),
    PillSample(id: "Pasted", events: records + [.dictation(.complete)]),
  ]

  /// The clocks run from the moment these are read.
  public static var video: [PillSample] {
    [
      PillSample(id: "Video, voice", events: filming),
      PillSample(id: "Video, silence", events: filming + [.level(0)]),
      PillSample(id: "Video, hovered", events: filming + [.hover(.pill)]),
      PillSample(id: "Video, trash pressed", events: filming + [.hover(.pill), .video(.trashPressed)]),
      PillSample(id: "Video beside captures", events: filming + [holding(2)]),
    ]
  }

  public static let drop: [PillSample] = [
    PillSample(id: "One capture", events: records + [holding(1)]),
    PillSample(id: "Six captures", events: records + [holding(6)]),
    PillSample(id: "One listed", events: records + [holding(1), .hover(.drop)]),
    PillSample(
      id: "Three listed, row hovered", events: records + [holding(3), .hover(.drop)], hoveredRow: "2"),
    PillSample(id: "Six listed", events: records + [holding(6), .hover(.drop)]),
  ]

  #if FEATURE_LEARN_FROM_EDITS
    public static let offers: [PillSample] = WordOffer.samples.map {
      PillSample(id: $0.name, events: [.offer($0.offer)])
    }
  #endif

  /// The manual paste prompt counts down from the moment these are read.
  public static var notices: [PillSample] {
    let deadline = HostTime.now().advanced(by: .seconds(7))
    return [
      PillSample(id: "Manual paste", events: records + [.dictation(.awaitingManualPaste(until: deadline))])
    ]
      + DictationFailureReason.shown.map { reason in
        PillSample(
          id: reason.overlayMessage?.description ?? "", events: records + [.dictation(.failed(reason))])
      }
  }
}
