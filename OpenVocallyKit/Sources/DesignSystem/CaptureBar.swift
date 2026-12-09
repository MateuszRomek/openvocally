#if FEATURE_CAPTURE
  import AppKit
  import SwiftUI

  /// The capture bar's values, as approved in its design review. Every
  /// literal of the bar and the Stop wing lives here.
  enum CaptureBarStyle {
    static let surface = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x18 / 255)
    static let red = Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255)
    static let redText = Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
    static let recordText = Color(red: 1, green: 0x47 / 255, blue: 0x66 / 255)
    static let badgeFill = Color(red: 0x2A / 255, green: 0x2A / 255, blue: 0x2E / 255)
    static let radius: CGFloat = 14
    static let inset: CGFloat = 5
    static let itemHeight: CGFloat = 32
    static let itemRadius: CGFloat = 8
    static let itemPadding: CGFloat = 10
    static let itemSpacing: CGFloat = 4
    static let iconSize: CGFloat = 15
    static let labelSize: CGFloat = 13
    static let closeIconSize: CGFloat = 12
    static let closeMinWidth: CGFloat = 28
    static let separatorHeight: CGFloat = 20
    static let separatorPadding: CGFloat = 2
    static let hoverFill = 0.06
    static let pressFill = 0.10
    static let selectedFill = 0.12
    static let idleText = 0.6
    static let disabledText = 0.25
    static let separatorOpacity = 0.12
    static func innerBorder(_ ic: Bool) -> Double { ic ? 0.35 : 0.14 }
    static func outerHairline(_ ic: Bool) -> Double { ic ? 0.9 : 0.6 }
    static let outerHairlineWidth: CGFloat = 0.5
    static let borderWidth: CGFloat = 1
    static let shadowOpacity = 0.35
    static let shadowRadius: CGFloat = 12
    static let shadowY: CGFloat = 8
    static let contactShadowOpacity = 0.2
    static let contactShadowRadius: CGFloat = 1.5
    static let pressScale: CGFloat = 0.97
    static let pressDuration = 0.1
    /// The hint strip under the bar: gap, badge and slack, reserved whether or not the badges show.
    static let badgeSize: CGFloat = 16
    static let badgeRadius: CGFloat = 4
    static let badgeTextSize: CGFloat = 10
    static let badgePadding: CGFloat = 3
    static let badgeText = 0.85
    static let badgeBorder = 0.15
    static let hintGap: CGFloat = 6
    static let hintStrip: CGFloat = hintGap + badgeSize + 8
    /// Transparent margin round the bar so its shadow is not clipped by the panel.
    static let margin: CGFloat = 24
    /// The Stop wing.
    static let wingHeight: CGFloat = 32
    static let wingRadius: CGFloat = 10
    static let wingMinWidth: CGFloat = 64
    static let wingFillHover = 0.16
    static let wingFillPress = 0.24
    static let stopHalo = 0.18
    static let stopHaloSize: CGFloat = 20
    static let stopSquare: CGFloat = 10
    static let stopSquareRadius: CGFloat = 2.5
    static let keycapFill = 0.14
    static let keycapText = 0.8
    static let trashWidth: CGFloat = 28
    static let wingSpring = Animation.spring(duration: 0.3, bounce: 0)
  }

  /// One choice on the capture bar.
  public enum CaptureBarItem: Sendable, CaseIterable {
    case screenshot, video, area, window, display

    public var title: String {
      switch self {
      case .screenshot: "Screenshot"
      case .video: "Video"
      case .area: "Area"
      case .window: "Window"
      case .display: "Display"
      }
    }

    var icon: String {
      switch self {
      case .screenshot: "camera"
      case .video: "video"
      case .area: "rectangle.dashed"
      case .window: "macwindow"
      case .display: "display"
      }
    }

    public var key: String {
      switch self {
      case .screenshot: "S"
      case .video: "V"
      case .area: "A"
      case .window: "W"
      case .display: "D"
      }
    }
  }

  /// The capture bar: close, Screenshot or Video, Area, Window or Display, and Capture or Record.
  /// Its size never changes: the primary label sits in a slot as wide as "Capture" and "Record",
  /// and the ⌘ keycap badges hang in a strip reserved under the bar.
  public struct CaptureBar: View {
    let video: Bool
    let target: CaptureBarItem
    let showsHints: Bool
    let offersVideo: Bool
    let increasedContrast: Bool?
    let reduceMotion: Bool?
    let choose: (CaptureBarItem) -> Void
    let capture: () -> Void
    let close: () -> Void
    let drag: ((NSEvent) -> Void)?
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    /// `increasedContrast` and `reduceMotion` force a variant; nil follows the system.
    public init(
      video: Bool, target: CaptureBarItem, showsHints: Bool, offersVideo: Bool = true,
      increasedContrast: Bool? = nil, reduceMotion: Bool? = nil,
      choose: @escaping (CaptureBarItem) -> Void = { _ in }, capture: @escaping () -> Void = {},
      close: @escaping () -> Void = {}, drag: ((NSEvent) -> Void)? = nil
    ) {
      self.video = video
      self.target = target
      self.showsHints = showsHints
      self.offersVideo = offersVideo
      self.increasedContrast = increasedContrast
      self.reduceMotion = reduceMotion
      self.choose = choose
      self.capture = capture
      self.close = close
      self.drag = drag
    }

    private var ic: Bool { increasedContrast ?? (contrast == .increased) }
    private var still: Bool { reduceMotion ?? systemReduceMotion }

    public var body: some View {
      HStack(spacing: 0) {
        Button(action: close) {
          Image(systemName: "xmark").font(.system(size: CaptureBarStyle.closeIconSize, weight: .semibold))
            .frame(minWidth: CaptureBarStyle.closeMinWidth)
        }
        .buttonStyle(GhostStyle(still: still))
        .help("Close  Esc")
        .accessibilityLabel("Close")
        .badge("esc", shown: showsHints)
        BarSeparator()
        option(.screenshot, selected: !video)
        option(.video, selected: video, enabled: offersVideo)
        BarSeparator()
        option(.area, selected: target == .area)
        option(.window, selected: target == .window)
        option(.display, selected: target == .display)
        BarSeparator()
        Button(action: capture) {
          ZStack {
            Text("Record").opacity(video ? 1 : 0)
            Text("Capture").opacity(video ? 0 : 1)
          }
          .foregroundStyle(video ? CaptureBarStyle.recordText : .white)
          .padding(.horizontal, CaptureBarStyle.itemPadding)
        }
        .buttonStyle(GhostStyle(still: still))
        .help(video ? "Record  ↩" : "Capture  ↩")
        .accessibilityLabel(video ? "Record" : "Capture")
        .badge("↩", shown: showsHints)
      }
      .padding(CaptureBarStyle.inset)
      .background {
        BarSurface(increasedContrast: ic)
          .overlay { if let drag { BarDragArea(drag: drag) } }
      }
      .environment(\.colorScheme, .dark)
      .fixedSize()
      .padding(CaptureBarStyle.margin)
      .padding(.bottom, CaptureBarStyle.hintStrip)
    }

    private func option(_ item: CaptureBarItem, selected: Bool, enabled: Bool = true) -> some View {
      Button {
        choose(item)
      } label: {
        HStack(spacing: CaptureBarStyle.itemSpacing) {
          Image(systemName: item.icon).font(.system(size: CaptureBarStyle.iconSize))
          Text(item.title)
        }
        .padding(.horizontal, CaptureBarStyle.itemPadding)
      }
      .buttonStyle(GhostStyle(selected: selected, still: still))
      .disabled(!enabled)
      .help("\(item.title)  \(item.key)")
      .accessibilityAddTraits(selected ? .isSelected : [])
      .badge(item.key, shown: showsHints)
    }
  }

  /// The bar's one button look: 32 tall, radius 8, white 6 % on hover, 10 % pressed, 12 % selected.
  struct GhostStyle: ButtonStyle {
    var selected = false
    var height = CaptureBarStyle.itemHeight
    var still = false

    func makeBody(configuration: Configuration) -> some View {
      GhostBody(configuration: configuration, selected: selected, height: height, still: still)
    }

    private struct GhostBody: View {
      let configuration: Configuration
      let selected: Bool
      let height: CGFloat
      let still: Bool
      @State private var hovering = false
      @Environment(\.isEnabled) private var enabled

      var body: some View {
        let fill =
          configuration.isPressed
          ? CaptureBarStyle.pressFill
          : selected ? CaptureBarStyle.selectedFill : hovering && enabled ? CaptureBarStyle.hoverFill : 0
        let text = !enabled ? CaptureBarStyle.disabledText : selected ? 1 : CaptureBarStyle.idleText
        configuration.label
          .font(.system(size: CaptureBarStyle.labelSize, weight: .medium))
          .foregroundStyle(.white.opacity(text))
          .frame(height: height)
          .background(RoundedRectangle(cornerRadius: CaptureBarStyle.itemRadius).fill(.white.opacity(fill)))
          .contentShape(RoundedRectangle(cornerRadius: CaptureBarStyle.itemRadius))
          .onHover { hovering = $0 }
          .scaleEffect(configuration.isPressed && !still ? CaptureBarStyle.pressScale : 1)
          .animation(
            still ? nil : .easeOut(duration: CaptureBarStyle.pressDuration), value: configuration.isPressed)
      }
    }
  }

  private struct BarSeparator: View {
    var body: some View {
      Rectangle().fill(.white.opacity(CaptureBarStyle.separatorOpacity))
        .frame(width: CaptureBarStyle.borderWidth, height: CaptureBarStyle.separatorHeight)
        .padding(.horizontal, CaptureBarStyle.separatorPadding)
    }
  }

  /// Solid #161618 with a white inner border, a black outer hairline and a soft lift.
  private struct BarSurface: View {
    let increasedContrast: Bool
    var body: some View {
      let radius = CaptureBarStyle.radius
      let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
      shape.fill(CaptureBarStyle.surface)
        .overlay(
          shape.strokeBorder(
            .white.opacity(CaptureBarStyle.innerBorder(increasedContrast)),
            lineWidth: CaptureBarStyle.borderWidth)
        )
        .overlay(
          RoundedRectangle(cornerRadius: radius + CaptureBarStyle.outerHairlineWidth, style: .continuous)
            .stroke(
              .black.opacity(CaptureBarStyle.outerHairline(increasedContrast)),
              lineWidth: CaptureBarStyle.outerHairlineWidth
            )
            .padding(-CaptureBarStyle.outerHairlineWidth / 2)
        )
        .shadow(
          color: .black.opacity(CaptureBarStyle.shadowOpacity), radius: CaptureBarStyle.shadowRadius,
          y: CaptureBarStyle.shadowY
        )
        .shadow(
          color: .black.opacity(CaptureBarStyle.contactShadowOpacity),
          radius: CaptureBarStyle.contactShadowRadius,
          y: 1)
    }
  }

  /// A keycap badge under a bar item, in the reserved strip; it shows and hides without motion.
  private struct HintBadge: View {
    let text: String
    var body: some View {
      let shape = RoundedRectangle(cornerRadius: CaptureBarStyle.badgeRadius)
      Text(text)
        .font(.system(size: CaptureBarStyle.badgeTextSize, weight: .medium, design: .monospaced))
        .foregroundStyle(.white.opacity(CaptureBarStyle.badgeText))
        .padding(.horizontal, CaptureBarStyle.badgePadding)
        .frame(minWidth: CaptureBarStyle.badgeSize, minHeight: CaptureBarStyle.badgeSize)
        .background(shape.fill(CaptureBarStyle.badgeFill))
        .overlay(
          shape.strokeBorder(
            .white.opacity(CaptureBarStyle.badgeBorder), lineWidth: CaptureBarStyle.outerHairlineWidth))
    }
  }

  extension View {
    fileprivate func badge(_ key: String, shown: Bool) -> some View {
      overlay(alignment: .bottom) {
        HintBadge(text: key)
          .offset(y: CaptureBarStyle.inset + CaptureBarStyle.hintGap + CaptureBarStyle.badgeSize)
          .opacity(shown ? 1 : 0)
          .transaction { $0.animation = nil }
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
  }

  /// Lets the bar's background, not its buttons, move the panel.
  private struct BarDragArea: NSViewRepresentable {
    let drag: (NSEvent) -> Void
    func makeNSView(context: Context) -> DragView { DragView(drag: drag) }
    func updateNSView(_ view: DragView, context: Context) { view.drag = drag }

    final class DragView: NSView {
      var drag: (NSEvent) -> Void
      init(drag: @escaping (NSEvent) -> Void) {
        self.drag = drag
        super.init(frame: .zero)
      }
      required init?(coder: NSCoder) { nil }
      override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
      override var mouseDownCanMoveWindow: Bool { false }
      override func mouseDown(with event: NSEvent) { drag(event) }
    }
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
      HStack(spacing: CaptureBarStyle.separatorPadding) {
        if confirming || forcesConfirm {
          Text("Discard recording?").font(.system(size: CaptureBarStyle.labelSize, weight: .medium))
            .foregroundStyle(.white).padding(.horizontal, CaptureBarStyle.itemRadius)
          Button("Discard", action: discard).buttonStyle(GhostStyle(height: 26, still: still))
            .foregroundStyle(CaptureBarStyle.redText)
          Button("Keep") { confirming = false }.buttonStyle(GhostStyle(height: 26, still: still))
        } else {
          Button(action: stop) {
            HStack(spacing: CaptureBarStyle.itemRadius) {
              glyphAndTime
              if expanded {
                Text("Stop recording").font(.system(size: CaptureBarStyle.labelSize, weight: .medium))
                  .foregroundStyle(.white)
                if let keyLabel {
                  Text(keyLabel)
                    .font(.system(size: CaptureBarStyle.badgeTextSize, weight: .semibold))
                    .foregroundStyle(.white.opacity(CaptureBarStyle.keycapText))
                    .padding(.horizontal, CaptureBarStyle.badgePadding)
                    .frame(minWidth: CaptureBarStyle.badgeSize, minHeight: CaptureBarStyle.badgeSize)
                    .background(
                      RoundedRectangle(cornerRadius: CaptureBarStyle.badgeRadius)
                        .fill(.white.opacity(CaptureBarStyle.keycapFill)))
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
              Image(systemName: "trash").font(.system(size: CaptureBarStyle.labelSize, weight: .medium))
                .frame(width: CaptureBarStyle.trashWidth)
            }
            .buttonStyle(GhostStyle(height: CaptureBarStyle.trashWidth, still: still))
            .help("Discard recording")
            .accessibilityLabel("Discard recording")
          }
        }
      }
      .padding(.horizontal, CaptureBarStyle.itemSpacing)
      .frame(height: CaptureBarStyle.wingHeight)
      .background(Capsule().fill(.black))
      .clipShape(Capsule())
      .animation(still ? nil : CaptureBarStyle.wingSpring, value: expanded)
      .animation(still ? nil : CaptureBarStyle.wingSpring, value: confirming)
      .onHover { hovering = $0 }
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .global)
      } action: {
        shapeFrame($0)
      }
      .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var glyphAndTime: some View {
      HStack(spacing: CaptureBarStyle.badgeSize / 2 - 2) {
        ZStack {
          Circle().fill(CaptureBarStyle.red.opacity(CaptureBarStyle.stopHalo))
            .frame(width: CaptureBarStyle.stopHaloSize, height: CaptureBarStyle.stopHaloSize)
          RoundedRectangle(cornerRadius: CaptureBarStyle.stopSquareRadius).fill(CaptureBarStyle.red)
            .frame(width: CaptureBarStyle.stopSquare, height: CaptureBarStyle.stopSquare)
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
        .font(.system(size: CaptureBarStyle.labelSize, weight: .semibold).monospacedDigit())
        .foregroundStyle(CaptureBarStyle.redText)
    }
  }

  private struct WingStyle: ButtonStyle {
    let hovering: Bool
    let still: Bool
    func makeBody(configuration: Configuration) -> some View {
      let fill =
        configuration.isPressed ? CaptureBarStyle.wingFillPress : hovering ? CaptureBarStyle.wingFillHover : 0
      configuration.label
        .padding(.horizontal, CaptureBarStyle.itemRadius)
        .frame(minWidth: CaptureBarStyle.wingMinWidth, minHeight: CaptureBarStyle.wingHeight)
        .background(
          RoundedRectangle(cornerRadius: CaptureBarStyle.itemRadius).fill(CaptureBarStyle.red.opacity(fill))
            .padding(.vertical, 3)
        )
        .contentShape(Rectangle())
        .scaleEffect(configuration.isPressed && !still ? CaptureBarStyle.pressScale : 1)
    }
  }
#endif
