import AppKit
import DesignSystem
import OverlayCore
import SwiftUI

struct PillDrop: View {
  let drawing: PillDrawing
  let pose: PillPose
  let thumbnails: [String: NSImage]
  let isStill: Bool
  let hoveredRow: String?
  let actions: PillActions

  var body: some View {
    let frame = pose.drop
    let shape = RoundedRectangle(cornerRadius: PillPose.radius(of: frame), style: .circular)
    let isOpen = drawing.scene.drop?.isListOpen ?? false
    let count = drawing.captures.count
    ZStack(alignment: .topLeading) {
      if isOpen {
        CaptureDropList(
          items, hoveredRow: hoveredRow, reduceMotion: isStill, holdsHover: drawing.standsStill,
          remove: { actions.request(.remove(fileName: $0)) }
        )
        .transition(.opacity)
        .accessibilityAction(named: "Close list") { actions.send(.leave(.drop)) }
      }
      // It stays mounted, because a view on its way out would not follow the middle of the drop.
      Sprung(Double(count), on: countAnimation, isCut: drawing.standsStill) {
        RollingNumber(value: $0, isStill: isStill)
      }
      .scaleEffect(pose.dropScale)
      .opacity(pose.numberOpacity)
      .frame(
        width: isStill ? OverlayMetrics.pillHeight : frame.width,
        height: isStill ? OverlayMetrics.pillHeight : frame.height
      )
      .allowsHitTesting(false)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(count == 1 ? "1 capture" : "\(count) captures")
      .accessibilityAddTraits(.isButton)
      .accessibilityHint("Opens the list")
      .accessibilityAction { actions.send(.hover(.drop)) }
      .accessibilityHidden(isOpen)
    }
    .animation((isOpen ? Motion.pillSwap : .pillHover).resolved(reduceMotion: isStill), value: isOpen)
    .geometryGroup()
    .opacity(pose.dropContentOpacity)
    .frame(width: frame.width, height: frame.height, alignment: .topLeading)
    .clipShape(shape)
    .contentShape(shape)
    .accessibilityHidden(drawing.scene.drop == nil)
    .offset(x: frame.midX, y: frame.minY)
  }

  private var countAnimation: Animation? {
    drawing.isNewDrop ? nil : Motion.dropCount.resolved(reduceMotion: isStill)
  }

  private var items: [CaptureDropList.Item] {
    drawing.captures.map {
      CaptureDropList.Item(id: $0.id, thumbnail: thumbnails[$0.fileName], video: $0.video, source: $0.source)
    }
  }
}

struct RollingNumber: View {
  let value: Double
  let isStill: Bool

  private static let travel: CGFloat = 11
  private static let blur: CGFloat = 2.5

  var body: some View {
    let low = (value + 0.001).rounded(.down)
    let part = max(0, value - low)
    ZStack {
      digit(low, away: part, direction: -1)
      if part > 0.01 { digit(low + 1, away: 1 - part, direction: 1) }
    }
  }

  private func digit(_ number: Double, away: Double, direction: CGFloat) -> some View {
    Text(Int(number), format: .number).textStyle(.dropCount)
      .opacity(1 - away)
      .blur(radius: isStill ? 0 : Self.blur * away)
      .offset(y: isStill ? 0 : Self.travel * away * direction)
  }
}
