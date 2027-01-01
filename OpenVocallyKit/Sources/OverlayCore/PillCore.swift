import CoreGraphics
import DictationCore

/// The dictation pill as a reducer: events in, frames for each display out.
package struct PillCore: Sendable {
  /// How long `.starting` shows as recording before it admits the mic is still connecting.
  package static let connectingDelay: Duration = .milliseconds(300)
  /// Longer than the gap between words, so the clock never flickers inside a sentence.
  package static let silenceDelay: Duration = .milliseconds(800)
  /// Of the voice's loudness. A room that swings by 6 dB reads up to 0.20.
  package static let speechThreshold: Float = 0.22
  /// How long the pill holds still after the release. A short dictation pastes in 150 to 250 ms, before
  /// any wave starts. A model that takes up to 500 ms still shows it works.
  package static let longWaitDelay: Duration = .milliseconds(300)
  /// How long a hover outlasts the pointer, so a slip off the edge closes nothing.
  package static let hoverGrace: Duration = .milliseconds(160)

  var inputs = PillInputs()
  /// The scene last shown on the active display, kept only to compare the next one with.
  private(set) var committed = PillScene.hidden

  package init() {}

  package var scene: PillScene { inputs.scene }

  /// A shape is under the pointer, or was within `hoverGrace`.
  package var isHovered: Bool { inputs.hover != nil }

  /// The display under the pointer, whether or not the pill may show there.
  package var pointerDisplay: CGDirectDisplayID? { inputs.pointerDisplay }

  /// The display under the pointer when it has a menu bar, where the pill shows. While an offered word
  /// is being typed, the display it is typed on.
  package var activeDisplay: CGDirectDisplayID? {
    guard let display = inputs.display, inputs.menuBarDisplays.contains(display) else {
      return nil
    }
    return display
  }

  /// When the next `.tick` is due, or nil when nothing waits on time.
  package var nextDeadline: HostTime? {
    [inputs.connectingDeadline, inputs.longWaitDeadline, inputs.hover?.endsAt].compactMap(\.self).min()
  }

  /// Applies `event` and returns the frame to show on each display, none when nothing visible changed.
  ///
  /// Send a `.displays` and a `.pointer` event before anything can show: until the pointer is on a
  /// display with a menu bar, events update the state but show nothing.
  package mutating func send(_ event: PillEvent, at now: HostTime) -> [CGDirectDisplayID: PillFrame] {
    let oldDisplay = activeDisplay
    inputs.apply(event, at: now)
    let display = activeDisplay
    if display != oldDisplay { inputs.hover = nil }
    let scene = inputs.scene

    if let display, display == oldDisplay {
      guard scene != committed else { return [:] }
      let frame = PillFrame(scene: scene, isInstant: isInstant(scene, on: event))
      committed = scene
      return [display: frame]
    }

    var frames: [CGDirectDisplayID: PillFrame] = [:]
    if let oldDisplay, committed != .hidden {
      frames[oldDisplay] = PillFrame(scene: .hidden, isInstant: false)
    }
    if let display, scene != .hidden {
      frames[display] = PillFrame(scene: scene, isInstant: true)
    }
    committed = display == nil ? .hidden : scene
    return frames
  }

  /// A pill that comes out holds its content already. So does one that a key press starts a dictation
  /// in, whatever it showed, or takes away. A microphone that records after the wait only swaps the
  /// word for the voice.
  private func isInstant(_ scene: PillScene, on event: PillEvent) -> Bool {
    if committed == .hidden || scene.lead == .voice(.starting) { return true }
    guard event.isKey else { return false }
    if case .voice = committed.lead { return scene == .hidden }
    return true
  }
}
