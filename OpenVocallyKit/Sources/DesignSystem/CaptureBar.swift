#if FEATURE_CAPTURE
  import AppKit
  import SwiftUI

  /// The capture bar's values, as approved in the polish lab's variant F. Every literal of the
  /// bar and the Stop wing lives here; docs/design.md gives each one's reason.
  enum CaptureBarStyle {
    static let red = Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255)
    static let redText = Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
    static let recordText = Color(red: 1, green: 0x47 / 255, blue: 0x66 / 255)
    static let badgeFill = Color(red: 0x2A / 255, green: 0x2A / 255, blue: 0x2E / 255)
    static let radius: CGFloat = 13
    static let inset: CGFloat = 5
    static let itemHeight: CGFloat = 32
    static let itemRadius: CGFloat = 8
    static let itemPadding: CGFloat = 10
    static let itemSpacing: CGFloat = 4
    static let itemGap: CGFloat = 2
    static let closeMinWidth: CGFloat = 28
    static let dividerHeight: CGFloat = 20
    static let dividerSpace: CGFloat = 10
    static func divider(_ ic: Bool) -> Double { ic ? 0.55 : 0.40 }
    static let labelSelected = 1.0
    static let labelHover = 0.88
    static func labelUnselected(_ ic: Bool) -> Double { ic ? 0.80 : 0.62 }
    static func selection(_ ic: Bool) -> Double { ic ? 0.24 : 0.15 }
    static let outlineIC = 0.30
    /// The Stop wing's ghost buttons.
    static let hoverFill = 0.06
    static let pressFill = 0.10
    static let selectedFill = 0.12
    static let outerHairlineWidth: CGFloat = 0.5
    static let borderWidth: CGFloat = 1
    /// The hint strip under the bar: gap, badge and slack, reserved whether or not the badges show.
    static let badgeSize: CGFloat = 16
    static let badgeRadius: CGFloat = 4
    static let badgePadding: CGFloat = 3
    static let badgeBorder = 0.15
    static let hintGap: CGFloat = 6
    static let hintStrip: CGFloat = hintGap + badgeSize + 8
    /// Transparent margin round the bar so its glass edge is not clipped by the panel.
    static let margin: CGFloat = 24
    /// The Stop wing.
    static let wingHeight: CGFloat = 32
    static let wingRadius: CGFloat = 10
    static let wingMinWidth: CGFloat = 64
    static let confirmHeight: CGFloat = 26
    static let wingFillHover = 0.16
    static let wingFillPress = 0.24
    static let stopHalo = 0.18
    static let stopHaloSize: CGFloat = 20
    static let stopSquare: CGFloat = 10
    static let stopSquareRadius: CGFloat = 2.5
    static let keycapFill = 0.14
    static let trashWidth: CGFloat = 28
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

  /// The capture bar: close, Screenshot or Video, Area, Window or Display, and Capture or Record,
  /// split by dividers on dark-tinted glass. Its size never changes: the primary label sits in a
  /// slot as wide as "Capture" and "Record", and the ⌘ keycap badges hang in a strip reserved
  /// under the bar. A click slides each group's selection; a key moves it at once.
  public struct CaptureBar: View {
    let video: Bool
    let target: CaptureBarItem
    let showsHints: Bool
    let increasedContrast: Bool?
    let reduceMotion: Bool?
    let hovered: CaptureBarItem?
    let choose: (CaptureBarItem) -> Void
    let capture: () -> Void
    let close: () -> Void
    let drag: ((NSEvent) -> Void)?
    @Namespace private var selection
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    /// `increasedContrast` and `reduceMotion` force a variant and `hovered` pins an item's hover,
    /// for the Design Gallery; nil follows the system and the pointer.
    public init(
      video: Bool, target: CaptureBarItem, showsHints: Bool, increasedContrast: Bool? = nil,
      reduceMotion: Bool? = nil, hovered: CaptureBarItem? = nil,
      choose: @escaping (CaptureBarItem) -> Void = { _ in }, capture: @escaping () -> Void = {},
      close: @escaping () -> Void = {}, drag: ((NSEvent) -> Void)? = nil
    ) {
      self.video = video
      self.target = target
      self.showsHints = showsHints
      self.increasedContrast = increasedContrast
      self.reduceMotion = reduceMotion
      self.hovered = hovered
      self.choose = choose
      self.capture = capture
      self.close = close
      self.drag = drag
    }

    private var ic: Bool { increasedContrast ?? (contrast == .increased) }
    private var still: Bool { reduceMotion ?? systemReduceMotion }

    public var body: some View {
      let shape = RoundedRectangle(cornerRadius: CaptureBarStyle.radius, style: .continuous)
      HStack(spacing: 0) {
        Button(action: close) {
          Image(systemName: "xmark").textStyle(.callout).fontWeight(.semibold)
            .frame(minWidth: CaptureBarStyle.closeMinWidth)
        }
        .buttonStyle(BarItemStyle(ic: ic, still: still))
        .help("Close  Esc")
        .accessibilityLabel("Close")
        .badge("esc", shown: showsHints)
        BarDivider(ic: ic)
        HStack(spacing: CaptureBarStyle.itemGap) {
          option(.screenshot, selected: !video, group: "mode")
          option(.video, selected: video, group: "mode")
        }
        BarDivider(ic: ic)
        HStack(spacing: CaptureBarStyle.itemGap) {
          option(.area, selected: target == .area, group: "target")
          option(.window, selected: target == .window, group: "target")
          option(.display, selected: target == .display, group: "target")
        }
        BarDivider(ic: ic)
        Button(action: capture) {
          ZStack {
            Text("Record").opacity(video ? 1 : 0)
            Text("Capture").opacity(video ? 0 : 1)
          }
          .padding(.horizontal, CaptureBarStyle.itemPadding)
        }
        .buttonStyle(
          BarItemStyle(
            ic: ic, still: still, tint: video ? CaptureBarStyle.recordText : Color(nsColor: .white))
        )
        .help(video ? "Record  ↩" : "Capture  ↩")
        .accessibilityLabel(video ? "Record" : "Capture")
        .badge("↩", shown: showsHints)
      }
      .padding(CaptureBarStyle.inset)
      .background { if let drag { BarDragArea(drag: drag) } }
      .surface(.darkControl, in: shape)
      .overlay {
        if ic {
          shape.strokeBorder(
            Color(nsColor: .white).opacity(CaptureBarStyle.outlineIC), lineWidth: CaptureBarStyle.borderWidth)
        }
      }
      .environment(\.colorScheme, .dark)
      .fixedSize()
      .padding(CaptureBarStyle.margin)
      .padding(.bottom, CaptureBarStyle.hintStrip)
    }

    private func option(_ item: CaptureBarItem, selected: Bool, group: String) -> some View {
      Button {
        withAnimation(Motion.slide.resolved(reduceMotion: still)) { choose(item) }
      } label: {
        HStack(spacing: CaptureBarStyle.itemSpacing) {
          Image(systemName: item.icon).textStyle(.title3)
          Text(item.title)
        }
        .padding(.horizontal, CaptureBarStyle.itemPadding)
      }
      .buttonStyle(BarItemStyle(ic: ic, still: still, selected: selected, forcesHover: hovered == item))
      .background {
        if selected {
          RoundedRectangle(cornerRadius: CaptureBarStyle.itemRadius, style: .continuous)
            .fill(Color(nsColor: .white).opacity(CaptureBarStyle.selection(ic)))
            .matchedGeometryEffect(id: group, in: selection)
        }
      }
      .help("\(item.title)  \(item.key)")
      .accessibilityAddTraits(selected ? .isSelected : [])
      .badge(item.key, shown: showsHints)
    }
  }

  /// A bar item: no fill of its own, white at 100 % selected, 88 % under the pointer and 62 %
  /// (80 % under Increase Contrast) otherwise, or a fixed `tint`.
  private struct BarItemStyle: ButtonStyle {
    let ic: Bool
    let still: Bool
    var selected = false
    var forcesHover = false
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
      ItemBody(configuration: configuration, style: self)
    }

    private struct ItemBody: View {
      let configuration: Configuration
      let style: BarItemStyle
      @State private var hovering = false

      var body: some View {
        let hot = hovering || style.forcesHover
        let opacity =
          style.selected
          ? CaptureBarStyle.labelSelected
          : hot ? CaptureBarStyle.labelHover : CaptureBarStyle.labelUnselected(style.ic)
        configuration.label
          .textStyle(.body).fontWeight(.medium)
          .foregroundStyle(style.tint ?? Color(nsColor: .white).opacity(opacity))
          .frame(height: CaptureBarStyle.itemHeight)
          .contentShape(RoundedRectangle(cornerRadius: CaptureBarStyle.itemRadius))
          .onHover { hovering = $0 }
          .scaleEffect(configuration.isPressed && !style.still ? Motion.pressScale : 1)
          .animation(style.still ? nil : Motion.press.animation, value: configuration.isPressed)
      }
    }
  }

  /// The Stop wing's ghost buttons: 32 tall, radius 8, white 6 % on hover, 10 % pressed, 12 % selected.
  struct GhostStyle: ButtonStyle {
    var selected = false
    var height = CaptureBarStyle.itemHeight
    /// A label colour that replaces the hierarchical grey, such as Discard's red.
    var tint: Color?
    var still = false

    func makeBody(configuration: Configuration) -> some View {
      GhostBody(configuration: configuration, selected: selected, height: height, tint: tint, still: still)
    }

    private struct GhostBody: View {
      let configuration: Configuration
      let selected: Bool
      let height: CGFloat
      let tint: Color?
      let still: Bool
      @State private var hovering = false
      @Environment(\.isEnabled) private var enabled

      var body: some View {
        let fill =
          configuration.isPressed
          ? CaptureBarStyle.pressFill
          : selected ? CaptureBarStyle.selectedFill : hovering && enabled ? CaptureBarStyle.hoverFill : 0
        let text: HierarchicalShapeStyle = !enabled ? .tertiary : selected ? .primary : .secondary
        configuration.label
          .textStyle(.body).fontWeight(.medium)
          .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(text))
          .frame(height: height)
          .background(RoundedRectangle(cornerRadius: CaptureBarStyle.itemRadius).fill(.white.opacity(fill)))
          .contentShape(RoundedRectangle(cornerRadius: CaptureBarStyle.itemRadius))
          .onHover { hovering = $0 }
          .scaleEffect(configuration.isPressed && !still ? Motion.pressScale : 1)
          .animation(still ? nil : Motion.press.animation, value: configuration.isPressed)
      }
    }
  }

  /// A 1 by 20 pt rule between the bar's groups, 10 pt clear each side.
  private struct BarDivider: View {
    let ic: Bool
    var body: some View {
      Rectangle().fill(Color(nsColor: .white).opacity(CaptureBarStyle.divider(ic)))
        .frame(width: CaptureBarStyle.borderWidth, height: CaptureBarStyle.dividerHeight)
        .padding(.horizontal, CaptureBarStyle.dividerSpace)
    }
  }

  /// A keycap badge under a bar item, in the reserved strip; it shows and hides without motion.
  private struct HintBadge: View {
    let text: String
    var body: some View {
      let shape = RoundedRectangle(cornerRadius: CaptureBarStyle.badgeRadius)
      Text(text)
        .textStyle(.code).fontWeight(.medium)
        .foregroundStyle(.primary)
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
      HStack(spacing: CaptureBarStyle.itemGap) {
        if confirming || forcesConfirm {
          Text("Discard recording?").textStyle(.body).fontWeight(.medium)
            .foregroundStyle(.primary).padding(.horizontal, CaptureBarStyle.itemRadius)
          Button("Discard", action: discard)
            .buttonStyle(
              GhostStyle(height: CaptureBarStyle.confirmHeight, tint: CaptureBarStyle.redText, still: still))
          Button("Keep") { confirming = false }
            .buttonStyle(GhostStyle(height: CaptureBarStyle.confirmHeight, still: still))
        } else {
          Button(action: stop) {
            HStack(spacing: CaptureBarStyle.itemRadius) {
              glyphAndTime
              if expanded {
                Text("Stop recording").textStyle(.body).fontWeight(.medium)
                  .foregroundStyle(.primary)
                if let keyLabel {
                  Text(keyLabel)
                    .textStyle(.caption).fontWeight(.semibold)
                    .foregroundStyle(.primary)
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
              Image(systemName: "trash").textStyle(.body).fontWeight(.medium)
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
        .textStyle(.body).fontWeight(.semibold).monospacedDigit()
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
        .scaleEffect(configuration.isPressed && !still ? Motion.pressScale : 1)
    }
  }
#endif
