import SwiftUI

enum Palette {
  static let surface = Color(red: 0x16 / 255, green: 0x16 / 255, blue: 0x18 / 255)
  static let red = Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255)
  static let redText = Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255)
  static let recordText = Color(red: 1, green: 0x47 / 255, blue: 0x66 / 255)
}

extension Mode {
  var title: String { self == .screenshot ? "Screenshot" : "Video" }
  var icon: String { self == .screenshot ? "camera" : "video" }
  var key: String { self == .screenshot ? "S" : "V" }
}

extension Target {
  var title: String {
    switch self {
    case .area: "Area"
    case .window: "Window"
    case .display: "Display"
    }
  }
  var icon: String {
    switch self {
    case .area: "rectangle.dashed"
    case .window: "macwindow"
    case .display: "display"
    }
  }
  var key: String {
    switch self {
    case .area: "A"
    case .window: "W"
    case .display: "D"
    }
  }
}

// MARK: Shared pieces

private struct PressScale: ViewModifier {
  let pressed: Bool
  func body(content: Content) -> some View {
    if Tokens.reduceMotion {
      content
    } else {
      content.scaleEffect(pressed ? 0.97 : 1).animation(.easeOut(duration: 0.1), value: pressed)
    }
  }
}

/// The one secondary button style: 32 tall, radius 8, white 6 % hover, 10 % press, 12 % selected.
struct GhostStyle: ButtonStyle {
  var selected = false
  var height: CGFloat = 32

  func makeBody(configuration: Configuration) -> some View { GhostBody(configuration: configuration, selected: selected, height: height) }

  struct GhostBody: View {
    let configuration: Configuration
    let selected: Bool
    let height: CGFloat
    @State private var hovering = false

    var body: some View {
      let fill: Double = configuration.isPressed ? 0.10 : selected ? 0.12 : hovering ? 0.06 : 0
      configuration.label
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(selected ? 1 : 0.6))
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(fill)))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onHover { hovering = $0 }
        .modifier(PressScale(pressed: configuration.isPressed))
    }
  }
}

struct Keycap: View {
  let text: String
  let fill: Color
  var body: some View {
    Text(text)
      .font(.system(size: 10, weight: .semibold))
      .padding(.horizontal, 3)
      .frame(minWidth: 16, minHeight: 16)
      .background(RoundedRectangle(cornerRadius: 4).fill(fill))
  }
}

/// Keycap badge drawn under a bar item, outside the bar, in the panel's reserved bottom strip.
struct HintBadge: View {
  let text: String
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 4)
    Text(text)
      .font(.system(size: 10, weight: .medium, design: .monospaced))
      .foregroundStyle(.white.opacity(0.85))
      .padding(.horizontal, 3)
      .frame(minWidth: 16, minHeight: 16)
      .background(shape.fill(Color(red: 0x2A / 255, green: 0x2A / 255, blue: 0x2E / 255)))
      .overlay(shape.strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
  }
}

extension View {
  /// Hangs a hint badge below the view without touching layout; shows and hides with no animation.
  func hint(_ key: String, shown: Bool) -> some View {
    overlay(alignment: .bottom) {
      HintBadge(text: key)
        .offset(y: BarMetrics.barInset + BarMetrics.hintGap + 16)
        .opacity(shown ? 1 : 0)
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
    }
  }
}

enum BarMetrics {
  static let barInset: CGFloat = 5
  static let hintGap: CGFloat = 6
  static let margin: CGFloat = 24
  /// Transparent strip under the bar, sized for the badges, reserved whether or not they show.
  static let hintStrip: CGFloat = hintGap + 16 + 8
}

/// Shows one of two labels in a slot as wide as the wider one, so swapping them never moves anything.
struct WidestOf<A: View, B: View>: View {
  let showsFirst: Bool
  @ViewBuilder let first: A
  @ViewBuilder let second: B
  var body: some View {
    ZStack {
      first.opacity(showsFirst ? 1 : 0)
      second.opacity(showsFirst ? 0 : 1)
    }
  }
}

/// Lets the bar background, not its buttons, move the panel. See `CaptureController.dragBar`.
struct BarDragArea: NSViewRepresentable {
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

private struct Separator: View {
  var body: some View {
    Rectangle().fill(.white.opacity(0.12)).frame(width: 1, height: 20).padding(.horizontal, 2)
  }
}

/// Solid card: #161618, inner white 14 % border, outer black 60 % hairline, soft lift.
struct SolidSurface: View {
  let radius: CGFloat
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    shape.fill(Palette.surface)
      .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 1))
      .overlay(
        RoundedRectangle(cornerRadius: radius + 0.5, style: .continuous)
          .stroke(.black.opacity(0.6), lineWidth: 0.5).padding(-0.25))
      .shadow(color: .black.opacity(0.35), radius: 12, y: 8)
      .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
  }
}

// MARK: Bar

struct BarView: View {
  @Bindable var settings: LabSettings
  let capture: () -> Void
  let close: () -> Void
  let drag: (NSEvent) -> Void
  let resize: (CGSize) -> Void

  var body: some View {
    let words = settings.labels == .iconWord
    let hints = settings.showsHints
    HStack(spacing: 0) {
      Button(action: close) {
        Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).frame(minWidth: 28)
      }
      .buttonStyle(GhostStyle())
      .help("Close  Esc")
      Separator()
      HStack(spacing: 0) {
        ForEach(Mode.allCases, id: \.self) { m in
          option(m.title, m.icon, m.key, words: words, hints: hints, selected: settings.mode == m) { settings.mode = m }
        }
      }
      Separator()
      HStack(spacing: 0) {
        ForEach(Target.allCases, id: \.self) { t in
          option(t.title, t.icon, t.key, words: words, hints: hints, selected: settings.target == t) { settings.target = t }
        }
      }
      Separator()
      switch settings.primaryLook {
      case .native: NativePrimaryButton(video: settings.mode == .video, action: capture).hint("↩", shown: hints).padding(.leading, 4)
      case .plain: PlainPrimaryButton(video: settings.mode == .video, action: capture).hint("↩", shown: hints)
      case .custom: PrimaryButton(video: settings.mode == .video, action: capture).padding(.leading, 2)
      }
    }
    .padding(BarMetrics.barInset)
    .background { surface.overlay(BarDragArea(drag: drag)) }
    .environment(\.colorScheme, .dark)
    .fixedSize()
    .padding(BarMetrics.margin)
    .padding(.bottom, BarMetrics.hintStrip)
    .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
  }

  @ViewBuilder private var surface: some View {
    switch settings.surface {
    case .solid: SolidSurface(radius: 14)
    case .material:
      RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.12)))
    }
  }

  private func option(
    _ title: String, _ icon: String, _ key: String, words: Bool, hints: Bool, selected: Bool, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 4) {
        Image(systemName: icon).font(.system(size: 15))
        if words { Text(title) }
      }
      .padding(.horizontal, words ? 10 : 0)
      .frame(minWidth: 32)
    }
    .buttonStyle(GhostStyle(selected: selected))
    .help("\(title)  \(key)")
    .hint(key, shown: hints)
  }
}

struct NativePrimaryButton: View {
  let video: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) { PrimaryLabel(video: video) }
      .prominentStyle()
      .controlSize(.large)
      .tint(video ? .red : .accentColor)
      .keyboardShortcut(.defaultAction)
      .help(video ? "Record  ↩" : "Capture  ↩")
  }
}

/// The macOS Screenshot toolbar (⌘⇧5) draws Capture and Record as plain text.
struct PlainPrimaryButton: View {
  let video: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      PrimaryLabel(video: video)
        .foregroundStyle(video ? Palette.recordText : .white)
        .padding(.horizontal, 10)
    }
      .buttonStyle(GhostStyle())
      .keyboardShortcut(.defaultAction)
      .help(video ? "Record  ↩" : "Capture  ↩")
  }
}

private struct PrimaryLabel: View {
  let video: Bool
  var body: some View {
    WidestOf(showsFirst: video) { Text("Record") } second: { Text("Capture") }
  }
}

extension View {
  @ViewBuilder fileprivate func prominentStyle() -> some View {
    if #available(macOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
  }
}

struct PrimaryButton: View {
  let video: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        WidestOf(showsFirst: video) {
          HStack(spacing: 8) {
            Circle().fill(.white).frame(width: 8, height: 8)
            Text("Record")
          }
        } second: {
          Text("Capture")
        }
        Keycap(text: "↩", fill: video ? .white.opacity(0.2) : .black.opacity(0.1))
      }
      .font(.system(size: 13, weight: .semibold))
      .foregroundStyle(video ? .white : .black)
      .padding(.leading, 12).padding(.trailing, 8)
      .frame(height: 32)
      .background(Capsule().fill(video ? Palette.red : .white))
      .contentShape(Capsule())
    }
    .buttonStyle(PressOnly())
    .help(video ? "Record  ↩" : "Capture  ↩")
  }
}

private struct PressOnly: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .brightness(configuration.isPressed ? -0.06 : 0)
      .modifier(PressScale(pressed: configuration.isPressed))
  }
}

// MARK: Recording status

@Observable final class RecordingModel {
  let started: Date
  var confirmingDiscard = false
  var forceHover: Bool
  /// The visible notch shape in the hosting view's flipped coordinates; the panel hit-tests only this.
  var visibleRect: CGRect = .zero
  init(started: Date, forceHover: Bool) {
    self.started = started
    self.forceHover = forceHover
  }
}

/// Red stop square in a red-tinted circle, then the timer in red.
private struct StopGlyphTimer: View {
  let started: Date
  var body: some View {
    HStack(spacing: 6) {
      ZStack {
        Circle().fill(Palette.red.opacity(0.18)).frame(width: 20, height: 20)
        RoundedRectangle(cornerRadius: 2.5).fill(Palette.red).frame(width: 10, height: 10)
      }
      TimelineView(.periodic(from: started, by: 1)) { ctx in
        let s = max(0, Int(ctx.date.timeIntervalSince(started)))
        Text(String(format: "%d:%02d", s / 60, s % 60))
          .font(.system(size: 13, weight: .semibold).monospacedDigit())
          .foregroundStyle(Palette.redText)
      }
    }
  }
}

private struct WingStyle: ButtonStyle {
  let height: CGFloat
  let hovering: Bool
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .padding(.horizontal, 8)
      .frame(minWidth: 64, minHeight: height)
      .background(
        RoundedRectangle(cornerRadius: 8).fill(Palette.red.opacity(configuration.isPressed ? 0.24 : hovering ? 0.16 : 0))
          .padding(.vertical, 3))
      .contentShape(Rectangle())
      .modifier(PressScale(pressed: configuration.isPressed))
  }
}

/// Stop control plus its hover extras. Used by the notch wing and the Cap-style bar.
struct StopControl: View {
  @Bindable var model: RecordingModel
  let height: CGFloat
  let hovering: Bool
  let stop: () -> Void
  let discard: () -> Void

  var body: some View {
    HStack(spacing: 2) {
      if model.confirmingDiscard {
        Text("Discard recording?").font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
          .padding(.horizontal, 8)
        Button("Discard", action: discard).buttonStyle(GhostStyle(height: 26)).foregroundStyle(Palette.redText)
          .padding(.horizontal, 2)
        Button("Keep") { model.confirmingDiscard = false }.buttonStyle(GhostStyle(height: 26))
      } else {
        Button(action: stop) {
          HStack(spacing: 8) {
            StopGlyphTimer(started: model.started)
            if hovering {
              Text("Stop recording").font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
              Keycap(text: "⌃⌥⌘C", fill: .white.opacity(0.14)).foregroundStyle(.white.opacity(0.8))
            }
          }
        }
        .buttonStyle(WingStyle(height: height, hovering: hovering))
        .help("Stop recording  ⌃⌥⌘C")
        if hovering {
          Button { model.confirmingDiscard = true } label: {
            Image(systemName: "trash").font(.system(size: 13, weight: .medium)).frame(width: 28)
          }
          .buttonStyle(GhostStyle(height: 28))
          .help("Discard recording")
        }
      }
    }
    .padding(.horizontal, 4)
  }
}

/// Black pill hanging from the notch: empty left wing, notch gap, Stop wing on the right.
/// Without a notch, the Stop wing alone hangs from the top centre.
struct NotchStopView: View {
  @Bindable var model: RecordingModel
  let notchWidth: CGFloat?
  let height: CGFloat
  let stop: () -> Void
  let discard: () -> Void
  @State private var hovering = false

  static let leftWing: CGFloat = 64

  var body: some View {
    let expanded = hovering || model.forceHover || model.confirmingDiscard
    let radius: CGFloat = notchWidth == nil ? height / 2 : 10
    HStack(spacing: 0) {
      if let notchWidth {
        Image(systemName: "waveform").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.5))
          .frame(width: Self.leftWing)
        Color.clear.frame(width: notchWidth)
      }
      StopControl(model: model, height: height, hovering: expanded, stop: stop, discard: discard)
    }
    .frame(height: height)
    .background(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius).fill(.black))
    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius))
    .animation(Tokens.reduceMotion ? nil : .spring(duration: 0.3, bounce: 0), value: expanded)
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.visibleRect = $0 }
    .onHover { hovering = $0 }
    .environment(\.colorScheme, .dark)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: notchWidth == nil ? .top : .topLeading)
  }
}

/// Cap-style alternative: a 40 pt solid bar at bottom centre.
struct BarStopView: View {
  @Bindable var model: RecordingModel
  let stop: () -> Void
  let discard: () -> Void
  @State private var hovering = false

  var body: some View {
    StopControl(
      model: model, height: 32, hovering: hovering || model.forceHover || model.confirmingDiscard, stop: stop,
      discard: discard
    )
    .frame(height: 40)
    .background(SolidSurface(radius: 16))
    .onHover { hovering = $0 }
    .environment(\.colorScheme, .dark)
    .padding(24)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }
}

struct ChipView: View {
  var body: some View {
    Text("✓ Added").font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
      .padding(.horizontal, 12).frame(height: 28)
      .background(Capsule().fill(.black))
      .padding(8)
  }
}
