import SwiftUI

/// A level of a few steps, such as a speed tier, as short bars in `accent` ink. It carries no
/// label, so write the level's name beside it. Hidden from VoiceOver for the same reason.
public struct StepMeter: View {
  let level: Int
  let steps: Int

  public init(_ level: Int, of steps: Int) {
    self.level = level
    self.steps = steps
  }

  public var body: some View {
    HStack(spacing: 3) {
      ForEach(0..<steps, id: \.self) { step in
        Capsule()
          .fill(.token(step < level ? .accent : .separator))
          .frame(width: 18, height: Space.xs.points)
      }
    }
    .accessibilityHidden(true)
  }
}
