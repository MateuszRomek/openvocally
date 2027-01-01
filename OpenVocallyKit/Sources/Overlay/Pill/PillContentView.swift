import DesignSystem
import OverlayCore
import SwiftUI

struct PillContentView: View {
  let drawing: PillDrawing
  let isStill: Bool
  let actions: PillActions

  var body: some View {
    let key = drawing.content.map { Key($0, isStill: isStill) }
    ZStack {
      content
        .id(key)
        .transition(isStill ? .opacity : AnyTransition(PillSwap()))
    }
    .fixedSize()
    .animation(drawing.swapsAtOnce ? nil : Motion.pillSwap.resolved(reduceMotion: isStill), value: key)
  }

  @ViewBuilder private var content: some View {
    switch drawing.content {
    case .voice(_, let video?) where video.face == .discardQuestion:
      PillAnswers().modifier(PillFit(.fades(inset: OverlayMetrics.pillAnswerInset)))
    case .voice(let phase, let video):
      VoiceOrClock(phase: phase, video: video, isStill: isStill).modifier(PillFit(.shrinks))
    case .connecting: padded(PillWord.connecting, by: OverlayMetrics.pillInset)
    case .check:
      padded(
        PillCheck(isStill: isStill || drawing.isInstant),
        by: (OverlayMetrics.pillHeight - OverlayMetrics.glyphSize) / 2)
    case .notice(let alert): padded(PillNotice(alert: alert), by: OverlayMetrics.pillInset)
    #if FEATURE_LEARN_FROM_EDITS
      case .offer(let line):
        OfferLineView(line: line, isStill: isStill, actions: actions.offer)
          .modifier(PillFit(.fades(inset: OverlayMetrics.pillInset)))
    #endif
    case nil: EmptyView()
    }
  }

  private func padded(_ content: some View, by inset: CGFloat) -> some View {
    content.padding(.horizontal, inset).modifier(PillFit(.fades(inset: inset)))
  }

  /// What makes two contents different. Under Reduce Motion the parts of a video do not slide into
  /// each other, so each face is a content of its own, and so is an offer that widened for typing.
  private enum Key: Hashable {
    case voice
    case clock(isControls: Bool)
    case filming
    case answers
    case connecting
    case check
    case notice(String)
    #if FEATURE_LEARN_FROM_EDITS
      case offer(heard: String, isWidened: Bool)
    #endif

    init(_ content: PillContent, isStill: Bool) {
      switch content {
      case .voice(_, let video?) where video.face == .discardQuestion: self = .answers
      case .voice(_, let video?) where isStill:
        self = video.face == .voice ? .filming : .clock(isControls: video.face == .controls)
      case .voice: self = .voice
      case .connecting: self = .connecting
      case .check: self = .check
      case .notice(let alert): self = .notice(alert.accessibilityLabel)
      #if FEATURE_LEARN_FROM_EDITS
        case .offer(let line):
          self = .offer(heard: line.offer.heard, isWidened: isStill && line.offer.step == .editing)
      #endif
      }
    }
  }
}

extension EnvironmentValues {
  /// The pill's width at this moment, nil where it never moves. It also reaches a content on its
  /// way out, which gets no new values any other way.
  @Entry var pillWidth: CGFloat?
}

/// Keeps a content, side padding included, inside a pill that is narrower than it.
private struct PillFit: ViewModifier {
  enum Rule {
    /// Words would be cut mid-letter, so they are gone once the padding is used up.
    case fades(inset: CGFloat)
    /// The voice is never dimmed, so it gets smaller.
    case shrinks
  }

  let rule: Rule
  @Environment(\.pillWidth) private var pillWidth

  init(_ rule: Rule) { self.rule = rule }

  func body(content: Content) -> some View {
    content
      .visualEffect { [rule, pillWidth] content, geometry in
        let (opacity, scale) = Self.fit(geometry.size.width, in: pillWidth, by: rule)
        return content.opacity(opacity).scaleEffect(scale)
      }
      // The width already moves on its own spring. A swap's curve on top would lag behind it.
      .animation(nil, value: pillWidth)
  }

  nonisolated private static func fit(
    _ width: CGFloat, in pillWidth: CGFloat?, by rule: Rule
  ) -> (opacity: Double, scale: CGFloat) {
    guard let pillWidth, width > 0 else { return (1, 1) }
    switch rule {
    case .fades(let inset): return (min(1, max(0, 1 - (width - pillWidth) / (2 * inset))), 1)
    case .shrinks:
      return (1, min(1, max(0, pillWidth - 2 * OverlayMetrics.pillVoiceInset) / width))
    }
  }
}

struct PillSwap: Transition {
  private static let blur: CGFloat = 6
  private static let scale: CGFloat = 0.9

  func body(content: Content, phase: TransitionPhase) -> some View {
    content
      .opacity(phase.isIdentity ? 1 : 0)
      .blur(radius: phase.isIdentity ? 0 : Self.blur)
      .scaleEffect(phase.isIdentity ? 1 : Self.scale)
  }
}

struct PillWord: View {
  static let connecting = PillWord(text: "Connecting")
  let text: String

  var body: some View {
    Text(text).textStyle(.body).fontWeight(.medium).lineLimit(1).fixedSize()
  }
}

private struct VoiceOrClock: View {
  let phase: VoiceMark.Phase
  let video: VideoScene?
  let isStill: Bool

  private static let stopRadius: CGFloat = 2.5
  private static let clockInset: CGFloat = 11

  var body: some View {
    let isFilming = video != nil
    let isControls = video?.face == .controls
    HStack(spacing: 0) {
      RoundedRectangle(cornerRadius: isControls ? Self.stopRadius : OverlayMetrics.pillDot / 2)
        .fill(.token(.recording))
        .frame(width: OverlayMetrics.pillDot, height: OverlayMetrics.pillDot)
        .scaleEffect(isFilming ? 1 : 0.6)
        .opacity(isFilming ? 1 : 0)
        .frame(width: isFilming ? OverlayMetrics.pillDotSlot : 0, alignment: .leading)
      ZStack {
        if let video, video.face != .voice {
          HStack(spacing: 0) {
            PillClock(since: video.firstFrameAt).offset(x: isControls ? 0 : Self.clockInset)
            Spacer(minLength: 0)
            if isControls {
              Image(systemName: "trash").textStyle(.callout).fontWeight(.medium)
                .foregroundStyle(.primary.opacity(OverlayMetrics.pillTrash))
                .transition(.opacity)
            }
          }
          .transition(swap)
        } else {
          VoiceMark(phase: phase, isStill: isStill).transition(swap)
        }
      }
      .frame(width: isFilming ? OverlayMetrics.pillVideoSlot : OverlayMetrics.pillMark.width)
    }
    .frame(height: OverlayMetrics.pillHeight)
    .animation(animation(.pillSwap), value: video?.face == .voice)
    .animation(animation(.pillHover), value: isControls)
    .animation(animation(.pillSwap), value: isFilming)
  }

  private var swap: AnyTransition { isStill ? .identity : AnyTransition(PillSwap()) }

  private func animation(_ motion: Motion) -> Animation? {
    isStill || phase == .working ? nil : motion.animation
  }
}

private struct PillClock: View {
  let since: Date

  var body: some View {
    TimelineView(.periodic(from: since, by: 1)) { context in
      Text(CaptureCaption.length(.seconds(max(0, context.date.timeIntervalSince(since)))))
        .textStyle(.body).fontWeight(.semibold).monospacedDigit().fixedSize()
    }
  }
}

/// The two answers to a video's trash. They say what they do, so the question needs no words and
/// the pill keeps its width. Keep sits where the trash was, so a double click loses nothing.
private struct PillAnswers: View {
  var body: some View {
    HStack(spacing: 0) {
      Text("Discard").foregroundStyle(.token(.destructive))
        .frame(width: OverlayMetrics.pillDiscardWidth, height: OverlayMetrics.pillHeight)
        .background(.token(.destructive).opacity(OverlayMetrics.pillDiscardFill))
      Text("Keep").frame(maxWidth: .infinity)
    }
    .textStyle(.subheadline).fontWeight(.medium)
    .frame(width: OverlayMetrics.pillVideoWidth)
    .clipShape(Capsule())
  }
}

struct PillCheck: View {
  let isStill: Bool

  var body: some View {
    CheckShape()
      .stroke(.token(.success), style: OverlayMetrics.pillCheckStroke)
      .frame(width: OverlayMetrics.glyphSize, height: OverlayMetrics.glyphSize)
      .modifier(Drawn(isStill: isStill))
  }

  /// The check runs from left to right the whole way, so uncovering it draws it.
  private struct Drawn: ViewModifier {
    let isStill: Bool
    @State private var hasAppeared = false

    func body(content: Content) -> some View {
      content
        .mask(alignment: .leading) {
          Rectangle()
            .padding(-OverlayMetrics.pillCheckStroke.lineWidth)
            .scaleEffect(x: isStill || hasAppeared ? 1 : 0, anchor: .leading)
        }
        .animation(isStill ? nil : Motion.pillCheck.animation, value: hasAppeared)
        .onAppear { hasAppeared = true }
    }
  }
}

struct PillNotice: View {
  let alert: OverlayAlert

  var body: some View {
    HStack(spacing: Space.s.points) {
      if alert.needsAttention { AttentionGlyph() }
      Text(alert.message).textStyle(.body).fontWeight(.medium).lineLimit(1)
      ForEach(alert.keys, id: \.self) { KeyCap($0) }
    }
    .fixedSize()
    .offset(y: alert.countdown == nil ? 0 : -OverlayMetrics.pillCountdownLift)
    .overlay {
      if let countdown = alert.countdown {
        CountdownBar(until: countdown.ends, total: countdown.total)
          .offset(y: OverlayMetrics.pillCountdownDrop)
      }
    }
  }
}

private struct AttentionGlyph: View {
  var body: some View {
    Image(systemName: "exclamationmark.triangle.fill")
      .textStyle(.overlayGlyph)
      .foregroundStyle(.token(.attention))
      .frame(width: OverlayMetrics.glyphSize, height: OverlayMetrics.glyphSize)
      .accessibilityHidden(true)
  }
}
