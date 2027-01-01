import Accessibility
import DesignSystem
import Models
import SwiftUI

extension ModelSpeed {
  var level: Int {
    switch self {
    case .instant: 3
    case .fast: 2
    case .slow: 1
    }
  }

  fileprivate var meaning: String {
    switch self {
    case .instant: "Under 0.25 s. The text is there as you let go."
    case .fast: "Under 0.5 s. A short beat, then the text."
    case .slow: "0.5 s or more. You wait for it."
    }
  }
}

/// Explains the speeds of the model rows.
struct SpeedGuideButton: View {
  @State private var isOpen = false

  var body: some View {
    Button {
      isOpen.toggle()
    } label: {
      Label("What the speeds mean", systemImage: "info.circle")
        .textStyle(.callout)
        .fontWeight(.regular)
        .foregroundStyle(.secondary)
    }
    .appButton(.inline, size: .small)
    .popover(isPresented: $isOpen, arrowEdge: .bottom) { SpeedGuide() }
  }
}

/// The three speeds, and a button that lets the user feel how long each one waits. Up and Down
/// choose a speed, and Space or Return stands in for the dictation shortcut.
struct SpeedGuide: View {
  private enum Trial: Equatable {
    case untried
    case holding
    case waiting
    case done
  }

  private static let sample = "Let’s move the Supabase migration to Friday."

  @State private var speed = ModelSpeed.instant
  @State private var trial = Trial.untried
  @State private var wait: Task<Void, Never>?
  @FocusState private var isFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Space.m.points) {
      VStack(spacing: Space.xxs.points) {
        ForEach(ModelSpeed.allCases, id: \.self) { tier($0) }
      }
      .padding(.horizontal, -Space.s.points)
      HStack(spacing: Space.m.points) {
        trialButton
        Text(result)
          .textStyle(.callout)
          .foregroundStyle(trial == .done ? .primary : .secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(height: Space.xxxl.points)
      Text("From letting go of the shortcut to the pasted text, on an M1 Pro.")
        .textStyle(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(Space.l)
    .frame(width: 344)
    .focusable()
    .focusEffectDisabled()
    .focused($isFocused)
    .onMoveCommand(perform: move)
    .onKeyPress(keys: [.space, .return], phases: [.down, .up]) { press in
      if press.phase == .down { hold() } else { letGo() }
      return .handled
    }
    .onAppear { isFocused = true }
    .onDisappear { wait?.cancel() }
  }

  private func tier(_ tier: ModelSpeed) -> some View {
    Button {
      choose(tier)
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: Space.m.points) {
        StepMeter(tier.level, of: ModelSpeed.allCases.count)
          .alignmentGuide(.firstTextBaseline) { $0[.bottom] + Space.xxs.points }
        VStack(alignment: .leading, spacing: Space.xxs.points) {
          Text(tier.name).textStyle(.body).fontWeight(.medium)
          Text(tier.meaning).textStyle(.callout).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
      }
      .padding(Space.s)
      .background(.token(.selection).opacity(tier == speed ? 1 : 0), in: Radius.small.shape)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)  // allowed: the row draws its own selection, as a sidebar row does
    .harnessTarget("tier-\(tier.name.lowercased())")
    .accessibilityAddTraits(tier == speed ? .isSelected : [])
  }

  private var trialButton: some View {
    Button(action: letGo) {
      ZStack {
        Text("Hold, then let go").opacity(trial == .holding ? 0 : 1)
        Text("Listening…").opacity(trial == .holding ? 1 : 0)
      }
    }
    .appButton()
    .simultaneousGesture(
      DragGesture(minimumDistance: 0)
        .onChanged { _ in hold() }
        .onEnded { _ in if trial == .holding { trial = .untried } }
    )
    .fixedSize()
    .harnessTarget("trial")
    .accessibilityLabel("Hold, then let go")
    .accessibilityHint("Shows a sample sentence after the wait of the chosen speed")
  }

  private var result: String {
    switch trial {
    case .untried: "Try the wait for yourself."
    case .holding, .waiting: ""
    case .done: Self.sample
    }
  }

  private func choose(_ tier: ModelSpeed) {
    wait?.cancel()
    speed = tier
    trial = .untried
  }

  private func move(_ direction: MoveCommandDirection) {
    let all = ModelSpeed.allCases
    guard let index = all.firstIndex(of: speed) else { return }
    switch direction {
    case .up where index > 0: choose(all[index - 1])
    case .down where index < all.count - 1: choose(all[index + 1])
    default: break
    }
  }

  private func hold() {
    guard trial != .holding else { return }
    wait?.cancel()
    trial = .holding
  }

  /// The text appears without an animation, because the moment it appears is the point.
  private func letGo() {
    wait?.cancel()
    trial = .waiting
    let speed = speed
    wait = Task {
      guard (try? await Task.sleep(for: speed.typicalWait, tolerance: .zero)) != nil else { return }
      trial = .done
      #if DEBUG
        ModelsHarness.spoken = .now
      #endif
      AccessibilityNotification.Announcement("\(speed.name). \(Self.sample)").post()
    }
  }
}
