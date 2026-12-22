import SwiftUI

/// Every literal of the Stop wing; docs/design.md gives each one's reason.
enum StopWingStyle {
  static let red = Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255)
  static let redText = Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
  static let itemRadius: CGFloat = 8
  static let itemSpacing: CGFloat = 4
  static let itemGap: CGFloat = 2
  static let hoverFill = 0.06
  static let pressFill = 0.10
  static let keycapSize: CGFloat = 16
  static let keycapRadius: CGFloat = 4
  static let keycapPadding: CGFloat = 3
  static let keycapFill = 0.14
  static let height: CGFloat = 32
  static let minWidth: CGFloat = 64
  static let confirmHeight: CGFloat = 26
  static let fillHover = 0.16
  static let fillPress = 0.24
  static let stopHalo = 0.18
  static let stopHaloSize: CGFloat = 20
  static let stopSquare: CGFloat = 10
  static let stopSquareRadius: CGFloat = 2.5
  static let trashWidth: CGFloat = 28
}

/// The Stop control of a recording video, under the notch: a red square and the timer. On
/// hover it widens with "Stop recording", the Capture key and a trash button; the trash asks
/// before it discards. It springs inside a fixed panel, so nothing around it moves.
public struct CaptureStopWing: View {
  let since: Date
  let elapsed: Duration?
  let keyLabel: String?
  let forcesHover: Bool
  let forcesConfirm: Bool
  let reduceMotion: Bool?
  let stop: () -> Void
  let discard: () -> Void
  let shapeFrame: (CGRect) -> Void
  @State private var hovering = false
  @State private var confirming = false
  @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

  /// `elapsed` freezes the clock and `forcesHover`/`forcesConfirm` pin a state, for the Design
  /// Gallery. `shapeFrame` reports the drawn shape in the hosting view, so the panel takes
  /// clicks only there.
  public init(
    since: Date, elapsed: Duration? = nil, keyLabel: String?, forcesHover: Bool = false,
    forcesConfirm: Bool = false, reduceMotion: Bool? = nil, stop: @escaping () -> Void = {},
    discard: @escaping () -> Void = {}, shapeFrame: @escaping (CGRect) -> Void = { _ in }
  ) {
    self.since = since
    self.elapsed = elapsed
    self.keyLabel = keyLabel
    self.forcesHover = forcesHover
    self.forcesConfirm = forcesConfirm
    self.reduceMotion = reduceMotion
    self.stop = stop
    self.discard = discard
    self.shapeFrame = shapeFrame
  }

  private var expanded: Bool { hovering || forcesHover || confirming || forcesConfirm }
  private var still: Bool { reduceMotion ?? systemReduceMotion }

  public var body: some View {
    HStack(spacing: StopWingStyle.itemGap) {
      if confirming || forcesConfirm {
        Text("Discard recording?").textStyle(.body).fontWeight(.medium)
          .foregroundStyle(.primary).padding(.horizontal, StopWingStyle.itemRadius)
        Button("Discard", action: discard)
          .buttonStyle(
            GhostStyle(height: StopWingStyle.confirmHeight, tint: StopWingStyle.redText, still: still))
        Button("Keep") { confirming = false }
          .buttonStyle(GhostStyle(height: StopWingStyle.confirmHeight, still: still))
      } else {
        Button(action: stop) {
          HStack(spacing: StopWingStyle.itemRadius) {
            glyphAndTime
            if expanded {
              Text("Stop recording").textStyle(.body).fontWeight(.medium)
                .foregroundStyle(.primary)
              if let keyLabel {
                Text(keyLabel)
                  .textStyle(.caption).fontWeight(.semibold)
                  .foregroundStyle(.primary)
                  .padding(.horizontal, StopWingStyle.keycapPadding)
                  .frame(minWidth: StopWingStyle.keycapSize, minHeight: StopWingStyle.keycapSize)
                  .background(
                    RoundedRectangle(cornerRadius: StopWingStyle.keycapRadius)
                      .fill(.white.opacity(StopWingStyle.keycapFill)))
              }
            }
          }
        }
        .buttonStyle(WingStyle(hovering: expanded, still: still))
        .help(keyLabel.map { "Stop recording  \($0)" } ?? "Stop recording")
        .accessibilityLabel("Stop recording")
        if expanded {
          Button {
            confirming = true
          } label: {
            Image(systemName: "trash").textStyle(.body).fontWeight(.medium)
              .frame(width: StopWingStyle.trashWidth)
          }
          .buttonStyle(GhostStyle(height: StopWingStyle.trashWidth, still: still))
          .help("Discard recording")
          .accessibilityLabel("Discard recording")
        }
      }
    }
    .padding(.horizontal, StopWingStyle.itemSpacing)
    .frame(height: StopWingStyle.height)
    .background(Capsule().fill(.black))
    .clipShape(Capsule())
    .animation(still ? nil : Motion.hoverExpand.animation, value: expanded)
    .animation(still ? nil : Motion.hoverExpand.animation, value: confirming)
    .onHover { hovering = $0 }
    .onGeometryChange(for: CGRect.self) {
      $0.frame(in: .global)
    } action: {
      shapeFrame($0)
    }
    .environment(\.colorScheme, .dark)
  }

  @ViewBuilder private var glyphAndTime: some View {
    HStack(spacing: StopWingStyle.keycapSize / 2 - 2) {
      ZStack {
        Circle().fill(StopWingStyle.red.opacity(StopWingStyle.stopHalo))
          .frame(width: StopWingStyle.stopHaloSize, height: StopWingStyle.stopHaloSize)
        RoundedRectangle(cornerRadius: StopWingStyle.stopSquareRadius).fill(StopWingStyle.red)
          .frame(width: StopWingStyle.stopSquare, height: StopWingStyle.stopSquare)
      }
      if let elapsed {
        clock(elapsed)
      } else {
        TimelineView(.periodic(from: since, by: 1)) { context in
          clock(.seconds(max(0, context.date.timeIntervalSince(since))))
        }
      }
    }
  }

  private func clock(_ elapsed: Duration) -> some View {
    Text(elapsed.formatted(.time(pattern: .minuteSecond)))
      .textStyle(.body).fontWeight(.semibold).monospacedDigit()
      .foregroundStyle(StopWingStyle.redText)
  }
}

private struct WingStyle: ButtonStyle {
  let hovering: Bool
  let still: Bool
  func makeBody(configuration: Configuration) -> some View {
    let fill =
      configuration.isPressed ? StopWingStyle.fillPress : hovering ? StopWingStyle.fillHover : 0
    configuration.label
      .padding(.horizontal, StopWingStyle.itemRadius)
      .frame(minWidth: StopWingStyle.minWidth, minHeight: StopWingStyle.height)
      .background(
        RoundedRectangle(cornerRadius: StopWingStyle.itemRadius).fill(StopWingStyle.red.opacity(fill))
          .padding(.vertical, 3)
      )
      .contentShape(Rectangle())
      .scaleEffect(configuration.isPressed && !still ? Motion.pressScale : 1)
  }
}

/// The Stop wing's ghost buttons: radius 8, white 6 % on hover and 10 % pressed.
private struct GhostStyle: ButtonStyle {
  let height: CGFloat
  /// A label colour that replaces the hierarchical grey, such as Discard's red.
  var tint: Color?
  let still: Bool

  func makeBody(configuration: Configuration) -> some View {
    GhostBody(configuration: configuration, height: height, tint: tint, still: still)
  }

  private struct GhostBody: View {
    let configuration: Configuration
    let height: CGFloat
    let tint: Color?
    let still: Bool
    @State private var hovering = false

    var body: some View {
      let fill =
        configuration.isPressed
        ? StopWingStyle.pressFill
        : hovering ? StopWingStyle.hoverFill : 0
      configuration.label
        .textStyle(.body).fontWeight(.medium)
        .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: StopWingStyle.itemRadius).fill(.white.opacity(fill)))
        .contentShape(RoundedRectangle(cornerRadius: StopWingStyle.itemRadius))
        .onHover { hovering = $0 }
        .scaleEffect(configuration.isPressed && !still ? Motion.pressScale : 1)
        .animation(still ? nil : Motion.press.animation, value: configuration.isPressed)
    }
  }
}
