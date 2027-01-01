import AppKit
import DesignSystem
import SwiftUI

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
        width: isListOpen || drawing.width > PillStage.width ? PillStage.listWidth : PillStage.width,
        height: isListOpen ? PillStage.listHeight : PillStage.height, alignment: .top
      )
      .clipped()
      .environment(meter)
      .environment(\.reduceMotionOverride, reduceMotion)
      #if FEATURE_LEARN_FROM_EDITS
        .environment(\.drawsTypedWord, true)
      #endif
  }
}
