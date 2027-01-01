import SwiftUI

enum OverlayMetrics {
  static let glyphSize: CGFloat = 14

  static let pillHeight: CGFloat = 36
  /// Between the resting pill and the housing or menu bar above it.
  static let pillGap: CGFloat = 8
  static let pillInset: CGFloat = 16
  static let pillVideoInset: CGFloat = 14
  /// What the voice keeps free at the ends of a pill too narrow for it.
  static let pillVoiceInset: CGFloat = 6
  static let pillAnswerInset: CGFloat = 6
  static let pillDot: CGFloat = 9
  static let pillDotSlot: CGFloat = 16
  static let pillVideoSlot: CGFloat = 54
  static let pillVideoWidth = pillDotSlot + pillVideoSlot + 2 * pillVideoInset
  static let pillTrashWidth: CGFloat = 32
  static let pillDiscardWidth: CGFloat = 55
  static let pillDiscardFill = 0.22
  static let pillCheckWidth: CGFloat = 2.4
  static let pillCheckStroke = StrokeStyle(
    lineWidth: pillCheckWidth, lineCap: .round, lineJoin: .round)
  static let pillCountdownDrop: CGFloat = 12
  static let pillCountdownLift: CGFloat = 2.5
  static let pillMark = CGSize(width: 47, height: 22)
  /// The fixed panel the pill moves inside, on every display: room for the widest pill, or for a
  /// recording pill with its open list and their shadows.
  static let pillCanvas = CGSize(width: 520, height: 270)
  static let pillRim = 0.13
  static let pillRimContrast = 0.6
  static let pillRimWidth: CGFloat = 0.5
  static let pillRimWidthContrast: CGFloat = 1
  static let pillShadow = 0.28
  static let pillShadowRadius: CGFloat = 10
  static let pillShadowDrop: CGFloat = 4
  static let pillTrash = 0.7
  static let pillHovered = 0.08
  static let pillPressed = 0.16
  static let pillGlow = 0.55
  static let pillGlowFrom = 0.25
  static let pillGlowRadius: CGFloat = 4
  /// The bars between two waves of the sweep.
  static let pillWorkRest = 0.4
  /// The voice mark while it transcribes under Reduce Motion.
  static let pillStillWorking = 0.55
  /// macOS reports a Dynamic Island as a notch. An island is about 70 wide, a notch about 185.
  static let islandMaxWidth: CGFloat = 120

  #if FEATURE_LEARN_FROM_EDITS
    static let offerHeard = 0.5
    static let offerArrow = 0.4
    /// The old word and the arrow under Increase Contrast.
    static let offerContrast = 0.8
    static let offerWordHovered = 0.12
    static let offerSelection = 0.3
    static let offerAdd = 0.18
    static let offerAddHovered = 0.27
    static let offerAddPressed = 0.34
  #endif

  /// The hardware notch's lower corners, for the Design Gallery.
  static let notchCornerRadius: CGFloat = 12
  /// The opacity of the one-pixel backing that keeps an idle panel unoccluded. Too faint to see.
  static let occlusionAnchorOpacity = 0.01
  /// For a display whose menu bar height is unknown.
  static let menuBarFallbackHeight: CGFloat = 32
  /// A 14 and 16 inch MacBook Pro notch, for previews on a Mac without one.
  static let notchSimulated = CGSize(width: 185, height: 32)
}
