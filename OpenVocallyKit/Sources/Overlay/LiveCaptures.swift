import DictationCore
import Foundation
import OverlayCore

/// A video that records until it is told to end.
public protocol CaptureRecording: Sendable {
  func stop()
  /// Ends it and throws its file away.
  func discard()
}

/// What the running dictation captures. It takes each pick of the capture overlay, follows the one
/// video that records, and tells the pill in the order things happen.
///
/// The Capture key is armed on the event tap's thread, so `CaptureGate` decides again here. The
/// overlay goes away as soon as the dictation leaves recording; the drop stays until it ends.
@MainActor public final class LiveCaptures {
  /// How the app takes and drops a capture of a session.
  public struct Taker {
    let shoot: @MainActor (CaptureSelection, SessionID) -> Void
    let record:
      @MainActor (
        CaptureSelection, SessionID, _ onStart: @escaping @Sendable (Date) -> Void,
        _ onEnd: @escaping @Sendable () -> Void
      ) -> any CaptureRecording
    let remove: @MainActor (_ fileName: String, SessionID) -> Void

    /// `onStart` gets the time of the first frame and `onEnd` may run on any thread.
    public init(
      shoot: @escaping @MainActor (CaptureSelection, SessionID) -> Void,
      record:
        @escaping @MainActor (
          CaptureSelection, SessionID, _ onStart: @escaping @Sendable (Date) -> Void,
          _ onEnd: @escaping @Sendable () -> Void
        ) -> any CaptureRecording,
      remove: @escaping @MainActor (_ fileName: String, SessionID) -> Void
    ) {
      self.shoot = shoot
      self.record = record
      self.remove = remove
    }
  }

  private let overlay: CaptureOverlay
  private let taker: Taker
  private let tell: @MainActor (NotchEvent) -> Void
  private var gate = CaptureGate(enabled: false)
  private var session: SessionID?
  /// From its pick until it is told to end or ends by itself. Its file may be sealed later.
  private var video: (id: UUID, recorder: any CaptureRecording)?

  public convenience init(overlay: CaptureOverlay, pill: NotchHost?, taker: Taker) {
    self.init(overlay: overlay, taker: taker) { [weak pill] in pill?.send($0) }
    pill?.onCaptureRequest = { [weak self] in self?.perform($0) }
  }

  init(overlay: CaptureOverlay, taker: Taker, tell: @escaping @MainActor (NotchEvent) -> Void) {
    self.overlay = overlay
    self.taker = taker
    self.tell = tell
    overlay.onStopVideo = { [weak self] in self?.perform(.stopVideo) }
    overlay.onSelect = { [weak self] in self?.take($0) }
  }

  public var isRecordingVideo: Bool { video != nil }

  /// The capture switch. Off in the middle of a video, the video ends and is kept.
  public func setEnabled(_ on: Bool) {
    gate.enabled = on
    guard !on else { return }
    overlay.dismiss()
    perform(.stopVideo)
  }

  /// Call it before the pill hears of the phase, so the overlay is gone first.
  public func follow(_ phase: DictationPhase, of session: SessionID?) {
    self.session = session
    gate.phaseDidChange(to: phase)
    guard !gate.admitsPress else { return }
    overlay.dismiss()
    // The pill hears of this end through its own phase. An event here would draw once more after
    // the release.
    video?.recorder.stop()
    video = nil
  }

  public func handle(_ key: CaptureKey, at pressedAt: HostTime, keyLabel: String?) {
    guard gate.admitsPress else { return }
    overlay.keyLabel = keyLabel
    overlay.handle(key, at: pressedAt)
  }

  /// The session's saved captures in pick order, after a pick, a sealed video or a removal.
  public func saved(_ captures: [ScreenCapture], in folder: URL?) {
    tell(.captures(captures.map { CaptureItem($0, in: folder) }))
  }

  private func take(_ selection: CaptureSelection) {
    guard let session else { return }
    guard selection.mode == .video else { return taker.shoot(selection, session) }
    tell(.video(.picked))
    let id = UUID()
    let recorder = taker.record(
      selection, session,
      { [weak self] startedAt in Task { @MainActor in self?.videoStarted(id, at: startedAt) } },
      { [weak self] in Task { @MainActor in self?.videoEnded(id) } })
    video = (id, recorder)
  }

  func perform(_ request: CaptureRequest) {
    switch request {
    case .stopVideo:
      guard let video else { return }
      video.recorder.stop()
      videoEnded(video.id)
    case .discardVideo:
      guard let video else { return }
      video.recorder.discard()
      videoEnded(video.id)
    case .remove(let fileName):
      guard let session else { return }
      taker.remove(fileName, session)
    }
  }

  private func videoStarted(_ id: UUID, at date: Date) {
    guard video?.id == id else { return }
    tell(.video(.started(firstFrameAt: date)))
  }

  /// A stop, a discard, the cap, the Stop in the macOS menu bar or a failure, whichever comes first.
  /// The next video may already record when this one's own end arrives.
  private func videoEnded(_ id: UUID) {
    guard video?.id == id else { return }
    video = nil
    overlay.endRecording()
    tell(.video(.ended))
  }
}

/// What the user asks for on the pill.
enum CaptureRequest: Sendable, Equatable {
  case stopVideo, discardVideo
  case remove(fileName: String)
}
