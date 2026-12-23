import AppKit
import DesignSystem
import DictationCore
import OverlayCore
import SwiftUI

/// A state of the pill for the Design Gallery, reached through the events a real dictation sends.
public struct PillSample: Identifiable, Sendable {
  public let id: String
  let events: [NotchEvent]
  var hoveredRow: String?

  @MainActor var drawing: PillDrawing { drawings.last ?? .hidden }

  /// Every frame on the way to the state. A quiet second passes before each silent level.
  @MainActor var drawings: [PillDrawing] {
    var core = NotchCore()
    var now = HostTime.now()
    var drawings: [PillDrawing] = []
    let display = DisplayID(rawValue: 0)
    for event in [.displays(withMenuBar: [display]), .pointer(movedOnto: display)] + events {
      if event == .level(0) { now = now.advanced(by: .seconds(1)) }
      if event == .tick, let deadline = core.nextDeadline { now = deadline }
      guard let frame = core.send(event, at: now).frames[display] else { continue }
      drawings.append(PillDrawing(frame, after: drawings.last ?? .hidden))
    }
    return drawings
  }
}

extension PillSample {
  private static let press: [NotchEvent] = [.dictation(.starting(.pushToTalk))]
  private static let records = press + [.dictation(.recording(.pushToTalk))]
  private static var filming: [NotchEvent] {
    records + [.video(.picked), .video(.started(firstFrameAt: .now.addingTimeInterval(-83)))]
  }

  private static let captures: [CaptureTally.Item] = [
    CaptureTally.Item(fileName: "1", source: "Safari"),
    CaptureTally.Item(fileName: "2", video: .seconds(42), source: "Xcode"),
    CaptureTally.Item(fileName: "3", source: "Figma"),
    CaptureTally.Item(fileName: "4", source: "Visual Studio Code"),
    CaptureTally.Item(fileName: "5"),
    CaptureTally.Item(fileName: "6", source: "Mail"),
  ]

  private static func holding(_ count: Int) -> NotchEvent { .captures(Array(captures.prefix(count))) }

  static let recording = PillSample(id: "Recording", events: records)

  public static let voice: [PillSample] = [
    PillSample(id: "Hidden", events: []),
    recording,
    PillSample(id: "Connecting", events: press + [.tick]),
    PillSample(id: "Transcribing", events: records + [.dictation(.transcribing)]),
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

  static let failures: [DictationFailureReason] = [
    .microphonePermissionDenied, .captureError(.noInputDevice), .captureError(.startTimedOut),
    .captureError(.stopTimedOut), .captureError(.deviceLost), .captureError(.captureFailed),
    .transcriptionError, .noSpeech, .modelNotInstalled, .pasteNotSupported, .pastePermissionDenied,
    .pasteRuntimeError, .nothingToPaste, .manualPasteExpired,
  ]

  /// The manual paste prompt counts down from the moment these are read.
  public static var notices: [PillSample] {
    let deadline = HostTime.now().advanced(by: .seconds(7))
    return [
      PillSample(id: "Manual paste", events: records + [.dictation(.awaitingManualPaste(until: deadline))])
    ]
      + failures.map { reason in
        PillSample(
          id: reason.overlayMessage?.description ?? "", events: records + [.dictation(.failed(reason))])
      }
  }
}

/// The edges a pill can flow out of.
public enum PillStage: String, CaseIterable, Sendable {
  case notch = "Notch"
  case island = "Dynamic Island"
  case bare = "No housing"

  static let height: CGFloat = 112
  static let listHeight: CGFloat = 264
  static let width: CGFloat = 300
  static let listWidth: CGFloat = 470
  private static let islandInset: CGFloat = 10.5

  var housing: CGSize? {
    switch self {
    case .notch: OverlayMetrics.notchSimulated
    case .island: CGSize(width: 70, height: 47.5)
    case .bare: nil
    }
  }

  private var menuBar: CGFloat { housing?.height ?? 24 }

  var placement: PillPlacement {
    let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
    var screen = ScreenGeometry(
      frame: frame, visibleFrame: CGRect(x: 0, y: 0, width: frame.width, height: frame.height - menuBar))
    if let housing {
      let side = CGSize(width: (frame.width - housing.width) / 2, height: housing.height)
      screen.safeAreaTop = housing.height
      screen.auxiliaryTopLeft = CGRect(origin: .zero, size: side)
      screen.auxiliaryTopRight = CGRect(origin: .zero, size: side)
    }
    return PillPlacement(screen, fallbackMenuBarHeight: menuBar)
  }

  @MainActor var desktop: some View {
    ZStack(alignment: .top) {
      Rectangle().fill(.token(.contentBackground))
      Rectangle().fill(.token(.separator)).frame(height: menuBar)
      switch self {
      case .notch:
        UnevenRoundedRectangle(
          bottomLeadingRadius: OverlayMetrics.notchCornerRadius,
          bottomTrailingRadius: OverlayMetrics.notchCornerRadius
        )
        .fill(Color(nsColor: .black)).frame(width: housing?.width, height: housing?.height)
      case .island:
        Capsule().fill(Color(nsColor: .black))
          .frame(width: housing?.width, height: menuBar - Self.islandInset)
          .padding(.top, Self.islandInset)
      case .bare: EmptyView()
      }
    }
  }
}

/// Renders the pill without a panel, for the Design Gallery.
public struct PillPreview: View {
  private let drawing: PillDrawing
  private let hoveredRow: String?
  private let stage: PillStage
  private let thumbnail: NSImage?
  private let reduceMotion: Bool
  private let increasedContrast: Bool
  @State private var meter: VoiceMeter

  /// `loudness` is how loud the voice is, and `thumbnail` stands in for every capture.
  public init(
    _ sample: PillSample, on stage: PillStage, loudness: Float = 0, thumbnail: NSImage? = nil,
    reduceMotion: Bool = false, increasedContrast: Bool = false
  ) {
    drawing = sample.drawing
    hoveredRow = sample.hoveredRow
    self.stage = stage
    self.thumbnail = thumbnail
    self.reduceMotion = reduceMotion
    self.increasedContrast = increasedContrast
    let meter = VoiceMeter()
    meter.hear(loudness)
    _meter = State(initialValue: meter)
  }

  public var body: some View {
    let thumbnails = thumbnail.map { image in drawing.captures.map { ($0.fileName, image) } } ?? []
    let isListOpen = drawing.scene.drop?.isListOpen ?? false
    stage.desktop
      .overlay(alignment: .top) {
        PillView(
          drawing: drawing, placement: stage.placement,
          thumbnails: Dictionary(uniqueKeysWithValues: thumbnails), increasedContrast: increasedContrast,
          hoveredRow: hoveredRow)
      }
      .frame(
        width: isListOpen ? PillStage.listWidth : PillStage.width,
        height: isListOpen ? PillStage.listHeight : PillStage.height, alignment: .top
      )
      .clipped()
      .environment(meter)
      .environment(\.reduceMotionOverride, reduceMotion)
  }
}
