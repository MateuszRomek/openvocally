import SwiftUI

/// Named animations.
public enum Motion: String, CaseIterable, Sendable {
  /// The notch grows to a bigger footprint for anything but a key press: a result arriving, the
  /// pointer bringing it to another display.
  case grow
  /// The notch shrinks to a smaller footprint, or leaves. Critically damped, so the shape never
  /// dips inside the hardware notch.
  case shrink
  /// The notch resizes because of a key press. Under Reduce Motion it is instant: a key's
  /// feedback, the recording mark on a press included, never fades in.
  case keyboard
  /// Notch content changes within one footprint. Pair it with `.transition(.blurReplace)`.
  case content
  /// The notch's meter bars follow the microphone level. Decoration: the bars freeze under
  /// Reduce Motion.
  case meter
  /// A banner or row appearing in a window.
  case windowReveal
  /// A row or section opening in place.
  case windowUnfold
  /// A pressed control shrinks to `pressScale` and back. Under Reduce Motion it dims instead.
  case press
  /// A control confirms an action, such as Copy turning into a checkmark.
  case confirm
  /// The confirmation goes back, faster than it came.
  case confirmEnd
  /// A key cap appears or goes down while a shortcut is recorded. Pair it with
  /// `.transition(.opacity)`.
  case keyCap
  /// The first-run welcome: icon, title, tagline and button arrive one after another,
  /// `introStagger` apart.
  case onboardingIntro
  /// An onboarding step slides in from the trailing side (the leading side going back), and a step's content swaps in
  /// place, such as Try it turning into "You're all set".
  case onboardingStep
  /// The onboarding step that leaves. Faster than the one that arrives.
  case onboardingExit
  /// A control widens in place on hover to show more, such as the Stop wing of a recording.
  case hoverExpand
  /// A tile lifts 1 pt with a shadow under the pointer. Decoration: instant under Reduce Motion.
  case lift
  /// A removed row fades out and the rows under it close the gap.
  case collapse
  /// The dictation pill flows out of the housing or the top edge.
  case pillEnter
  /// The same from a bare screen edge, where the pill falls half as far again. Slower to match, so it
  /// moves about as fast as under a notch.
  case pillEnterFar
  /// The pill goes back in. It passes the edge at speed, so no sliver lingers there, and what it
  /// overshoots is hidden.
  case pillExit
  /// The same into a bare screen edge.
  case pillExitFar
  /// The pill's width follows its form.
  case pillResize
  /// What the pill holds changes. Pair it with `PillSwap`.
  case pillSwap
  /// Stop, the clock and the trash answer the pointer on the pill.
  case pillHover
  /// The checkmark draws once the pasted pill has begun to shrink.
  case pillCheck
  /// The drop leaves the pill with the first capture.
  case dropLeave
  /// The drop flows back into the pill with the last capture.
  case dropReturn
  /// The number in the drop rolls to the next count.
  case dropCount
  /// The drop opens into the list of captures, and the list follows its rows.
  case listUnfold

  public var animation: Animation {
    switch self {
    case .grow: .spring(response: 0.3, dampingFraction: 0.9)
    case .shrink: .spring(response: 0.25, dampingFraction: 1)
    case .keyboard: .spring(response: 0.15, dampingFraction: 1)
    case .content: .smooth(duration: 0.3)
    case .meter: .linear(duration: 0.05)
    case .windowReveal: .timingCurve(0.23, 1, 0.32, 1, duration: 0.2)
    case .windowUnfold: .spring(response: 0.35, dampingFraction: 1)
    case .press: .timingCurve(0.23, 1, 0.32, 1, duration: 0.12)
    case .confirm: .spring(response: 0.2, dampingFraction: 1)
    case .confirmEnd: .timingCurve(0.23, 1, 0.32, 1, duration: 0.18)
    case .keyCap: .timingCurve(0.23, 1, 0.32, 1, duration: 0.15)
    case .onboardingIntro: .spring(response: 0.45, dampingFraction: 0.86)
    case .onboardingStep: .spring(response: 0.42, dampingFraction: 0.9)
    case .onboardingExit: .timingCurve(0.23, 1, 0.32, 1, duration: 0.18)
    case .hoverExpand: .spring(response: 0.3, dampingFraction: 1)
    case .lift: .easeOut(duration: 0.12)
    case .collapse: .easeOut(duration: 0.2)
    case .pillEnter, .pillEnterFar, .pillExit, .pillExitFar, .pillResize, .dropLeave, .dropReturn:
      .spring(flow ?? Spring())
    case .pillSwap: .easeOut(duration: 0.2)
    case .pillHover: .easeOut(duration: 0.14)
    case .pillCheck: .easeOut(duration: 0.26).delay(0.04)
    case .dropCount: .easeOut(duration: 0.24)
    case .listUnfold: .spring(duration: 0.36, bounce: 0.14)
    }
  }

  /// The springs that shape the dictation pill's outline, as values a test can step through.
  var flow: Spring? {
    switch self {
    case .pillEnter: Spring(duration: 0.4, bounce: 0.24)
    case .pillEnterFar: Spring(duration: 0.5, bounce: 0.15)
    case .pillExit: Spring(duration: 0.3, bounce: 0.15)
    case .pillExitFar: Spring(duration: 0.4, bounce: 0.2)
    case .pillResize: Spring(duration: 0.38, bounce: 0.2)
    case .dropLeave: Spring(duration: 0.5, bounce: 0.3)
    case .dropReturn: Spring(duration: 0.3, bounce: 0)
    default: nil
    }
  }

  /// The Reduce Motion variant: a short crossfade for anything that carries meaning, nothing
  /// for decoration or for a key's feedback. Views that move or resize switch to an opacity transition with it.
  var reduced: Animation? {
    switch self {
    case .grow, .shrink, .content, .pillEnter, .pillEnterFar, .pillExit, .pillExitFar, .pillResize,
      .pillSwap, .pillCheck, .dropLeave, .dropReturn, .dropCount, .listUnfold:
      .easeInOut(duration: 0.2)
    case .windowReveal, .windowUnfold: .easeOut(duration: 0.15)
    case .press: .easeOut(duration: 0.1)
    case .confirm, .confirmEnd: .easeInOut(duration: 0.15)
    case .keyCap: .easeOut(duration: 0.1)
    case .onboardingIntro, .onboardingStep: .easeInOut(duration: 0.2)
    case .onboardingExit, .hoverExpand, .collapse, .pillHover: .easeOut(duration: 0.15)
    case .meter, .keyboard, .lift: nil
    }
  }

  public func resolved(reduceMotion: Bool) -> Animation? {
    reduceMotion ? reduced : animation
  }

  static let pressScale: CGFloat = 0.97
  /// How dim `press` makes a control under Reduce Motion.
  static let pressDim: Double = 0.6
  /// How long a confirmation such as Copied stays before `confirmEnd`.
  static let confirmationHold: Duration = .seconds(1.2)
  /// How much faster than the system default a confirming symbol swap plays.
  static let symbolSpeed: Double = 1.5
  /// The gap between the welcome's elements under `onboardingIntro`.
  public static let introStagger: Double = 0.07
  /// How far an onboarding step travels as it enters or leaves.
  static let stepTravel: CGFloat = 20
  /// Entrances start this close to full size, never from nothing.
  static let appearScale: CGFloat = 0.9

  /// A badge that confirms a new state, such as the Active tag on the model just picked: it
  /// sharpens in from slightly small on `confirm` and leaves with a plain fade, faster than it
  /// came. A crossfade under Reduce Motion.
  @MainActor public static func confirmEntrance(reduceMotion: Bool) -> AnyTransition {
    guard !reduceMotion else { return .opacity }
    return .asymmetric(
      insertion: AnyTransition(.blurReplace).combined(with: .scale(scale: Motion.appearScale)),
      removal: AnyTransition.opacity.animation(Motion.confirmEnd.animation))
  }

  public enum StepDirection: Sendable {
    case forward
    case backward
  }

  /// An onboarding step: forward it enters from the trailing side with a light blur and the old
  /// step leaves to the leading side on the faster `onboardingExit`; backward mirrors both.
  /// A crossfade under Reduce Motion.
  @MainActor public static func stepTransition(_ direction: StepDirection, reduceMotion: Bool)
    -> AnyTransition
  {
    guard !reduceMotion else { return .opacity }
    let travel = direction == .forward ? stepTravel : -stepTravel
    return .asymmetric(
      insertion: AnyTransition(.blurReplace).combined(with: .offset(x: travel)),
      removal: AnyTransition(.blurReplace).combined(with: .offset(x: -travel))
        .animation(Motion.onboardingExit.animation))
  }
}

extension View {
  /// `animation(_:value:)` with the token's Reduce Motion variant when the setting is on.
  public func motion(_ motion: Motion, value: some Equatable) -> some View {
    modifier(MotionModifier(motion: motion, value: value))
  }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
  let motion: Motion
  let value: Value
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content.animation(motion.resolved(reduceMotion: reduceMotion), value: value)
  }
}
