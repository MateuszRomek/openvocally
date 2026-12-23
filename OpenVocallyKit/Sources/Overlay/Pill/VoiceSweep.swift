import AppKit
import SwiftUI

/// The sign of a long wait: the bars the voice left behind dim, and a wave runs through them from
/// the middle outward. Core Animation runs it in the render server, so this process draws nothing.
struct VoiceSweep: NSViewRepresentable {
  let held: [Double]

  func makeNSView(context: Context) -> VoiceSweepView { VoiceSweepView(held: held) }
  func updateNSView(_ view: VoiceSweepView, context: Context) {}
}

final class VoiceSweepView: NSView {
  let bars: [CALayer]

  private static let period = 1 / 1.5
  private static let samples = 24
  /// Where the wave's crest starts and ends, in bars from the middle, so both ends of a loop are
  /// out of sight.
  private static let start = -3.0
  private static let end = Double(VoiceMark.count / 2) + 3
  private static let lift = 0.5

  init(held: [Double]) {
    let began = CACurrentMediaTime()
    bars = held.enumerated().map { index, value in
      Self.bar(value, distance: VoiceMark.distance(index), began: began)
    }
    super.init(frame: CGRect(origin: .zero, size: OverlayMetrics.pillMark))
    wantsLayer = true
    for bar in bars { layer?.addSublayer(bar) }
  }

  @available(*, unavailable) required init?(coder: NSCoder) { nil }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index, bar) in bars.enumerated() {
      bar.position = CGPoint(
        x: bounds.midX + CGFloat(index - VoiceMark.count / 2) * VoiceMark.pitch, y: bounds.midY)
    }
    CATransaction.commit()
  }

  private static func bar(_ value: Double, distance: Double, began: CFTimeInterval) -> CALayer {
    let bar = CALayer()
    let size = CGSize(width: VoiceMark.barWidth, height: VoiceMark.barHeight(value))
    bar.bounds.size = size
    bar.backgroundColor = NSColor.white.cgColor
    bar.cornerRadius = VoiceMark.barWidth / 2
    bar.opacity = Float(VoiceMark.strength(value))

    // Every loop is the same but the first, which also dims the bar and lets its glow go.
    let held = VoiceMark.strength(value)
    let first = loop(value, distance: distance) {
      held + (OverlayMetrics.pillWorkRest - held) * min(1, $0 * 3)
    }
    if value > OverlayMetrics.pillGlowFrom {
      bar.shadowPath = CGPath(
        roundedRect: CGRect(origin: .zero, size: size), cornerWidth: bar.cornerRadius,
        cornerHeight: bar.cornerRadius, transform: nil)
      bar.shadowColor = NSColor.white.cgColor
      bar.shadowOffset = .zero
      bar.shadowRadius = OverlayMetrics.pillGlowRadius
      let glow = CABasicAnimation(keyPath: "shadowOpacity")
      glow.fromValue = OverlayMetrics.pillGlow * value
      glow.toValue = 0
      first.animations?.append(glow)
    }
    first.beginTime = began
    first.fillMode = .forwards
    first.isRemovedOnCompletion = false
    bar.add(first, forKey: "first")

    let next = loop(value, distance: distance) { _ in OverlayMetrics.pillWorkRest }
    next.beginTime = began + period
    next.repeatCount = .infinity
    bar.add(next, forKey: "sweep")
    return bar
  }

  /// One wave through a bar. `rest` is the bar's opacity without the wave, over the loop's 0...1.
  private static func loop(
    _ value: Double, distance: Double, rest: (Double) -> Double
  ) -> CAAnimationGroup {
    let shares = (0...samples).map { Double($0) / Double(samples) }
    let waves = shares.map { exp(-pow(distance - start - (end - start) * $0, 2) / 2.2) }
    let height = CAKeyframeAnimation(keyPath: "bounds.size.height")
    height.values = waves.map { VoiceMark.barHeight(value + (1 - value) * lift * $0) }
    let opacity = CAKeyframeAnimation(keyPath: "opacity")
    opacity.values = zip(shares, waves).map { share, wave in
      let rest = rest(share)
      return rest + (1 - rest) * wave
    }
    let group = CAAnimationGroup()
    group.animations = [height, opacity]
    group.duration = period
    return group
  }
}
