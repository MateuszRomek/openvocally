import DictationCore
import Foundation
import Synchronization
import Testing

@testable import Overlay
@testable import OverlayCore

@MainActor struct LiveCapturesTests {
  final class FakeVideo: CaptureRecording {
    let calls = Mutex<[String]>([])
    let onStart: @Sendable (Date) -> Void
    let onEnd: @Sendable () -> Void

    init(onStart: @escaping @Sendable (Date) -> Void, onEnd: @escaping @Sendable () -> Void) {
      self.onStart = onStart
      self.onEnd = onEnd
    }

    func stop() { calls.withLock { $0.append("stop") } }
    func discard() { calls.withLock { $0.append("discard") } }
    var heard: [String] { calls.withLock { $0 } }
  }

  @MainActor final class Desk {
    let overlay = CaptureOverlay()
    var events: [PillEvent] = []
    var videos: [FakeVideo] = []
    var shots: [SessionID] = []
    var removed: [String] = []
    private(set) var live: LiveCaptures!

    init() {
      live = LiveCaptures(
        overlay: overlay,
        taker: .init(
          shoot: { [unowned self] in shots.append($1) },
          record: { [unowned self] _, _, onStart, onEnd in
            let video = FakeVideo(onStart: onStart, onEnd: onEnd)
            videos.append(video)
            return video
          },
          remove: { [unowned self] name, _ in removed.append(name) }),
        tell: { [unowned self] in events.append($0) })
      live.setEnabled(true)
      live.follow(.recording(.toggle), of: .synthetic(1))
    }

    func pick(_ mode: CaptureMode) {
      overlay.onSelect(
        CaptureSelection(mode: mode, target: .init(CGRect(x: 0, y: 0, width: 9, height: 9), display: 1)))
    }

    func film() async {
      pick(.video)
      videos.last?.onStart(LiveCapturesTests.started)
      await settle()
    }

    /// The recorder reports from its own thread and hops to the main actor.
    func settle() async { for _ in 0..<20 { await Task.yield() } }
  }

  nonisolated static let started = Date(timeIntervalSince1970: 100)
  static let filming: [PillEvent] = [.video(.picked), .video(.started(firstFrameAt: started))]

  static func shot(_ name: String) -> ScreenCapture {
    ScreenCapture(fileName: name, kind: .screenshot, createdAt: 0)
  }

  static let clip = ScreenCapture(fileName: "clip.mp4", kind: .video(duration: .seconds(4)), createdAt: 0)

  static func items(_ captures: ScreenCapture...) -> PillEvent {
    .captures(captures.map { CaptureItem($0, in: nil) })
  }

  @Test func `a screenshot is taken for the session, and each saved list reaches the pill`() {
    let desk = Desk()
    desk.pick(.screenshot)
    #expect(desk.shots == [.synthetic(1)])
    #expect(desk.events.isEmpty)
    desk.live.saved([Self.shot("a")], in: nil)
    desk.live.saved([Self.shot("a"), Self.shot("b")], in: nil)
    #expect(desk.events == [Self.items(Self.shot("a")), Self.items(Self.shot("a"), Self.shot("b"))])
  }

  @Test func `Stop ends the video on the pill at once, and the file joins when it is sealed`() async {
    let desk = Desk()
    await desk.film()
    desk.live.perform(.stopVideo)
    #expect(desk.events == Self.filming + [.video(.ended)])
    #expect(desk.videos[0].heard == ["stop"])
    desk.videos[0].onEnd()
    await desk.settle()
    desk.live.saved([Self.clip], in: nil)
    #expect(desk.events == Self.filming + [.video(.ended), Self.items(Self.clip)])
  }

  @Test func `the Capture key stops a video like Stop`() async {
    let desk = Desk()
    await desk.film()
    desk.overlay.onStopVideo()
    #expect(desk.events.last == .video(.ended))
    #expect(desk.videos[0].heard == ["stop"])
  }

  @Test func `a confirmed discard ends the video and throws it away`() async {
    let desk = Desk()
    await desk.film()
    desk.live.perform(.discardVideo)
    #expect(desk.videos[0].heard == ["discard"])
    #expect(desk.events == Self.filming + [.video(.ended)])
  }

  @Test func `the cap ends the video while the dictation goes on`() async {
    let desk = Desk()
    await desk.film()
    desk.videos[0].onEnd()
    await desk.settle()
    #expect(desk.events == Self.filming + [.video(.ended)])
    #expect(!desk.live.isRecordingVideo)
    desk.live.perform(.stopVideo)
    #expect(desk.videos[0].heard.isEmpty)
  }

  @Test(arguments: [DictationPhase.stopping, .idle, .failed(.aborted), .failed(.noSpeech)])
  func `a release or Esc stops the video without an event of its own`(phase: DictationPhase) async {
    let desk = Desk()
    await desk.film()
    desk.live.follow(phase, of: .synthetic(1))
    desk.videos[0].onEnd()
    await desk.settle()
    #expect(desk.videos[0].heard == ["stop"])
    #expect(desk.events == Self.filming)
  }

  @Test func `the switch going off keeps the video, and it still joins`() async {
    let desk = Desk()
    desk.live.saved([Self.shot("a")], in: nil)
    await desk.film()
    desk.live.setEnabled(false)
    #expect(desk.videos[0].heard == ["stop"])
    desk.live.saved([Self.shot("a"), Self.clip], in: nil)
    #expect(
      desk.events == [Self.items(Self.shot("a"))] + Self.filming
        + [.video(.ended), Self.items(Self.shot("a"), Self.clip)])
  }

  @Test func `a late end of one video does not end the next`() async {
    let desk = Desk()
    await desk.film()
    desk.live.perform(.stopVideo)
    await desk.film()
    for _ in 0..<2 { desk.videos[0].onEnd() }
    desk.videos[0].onStart(.now)
    await desk.settle()
    #expect(desk.events == Self.filming + [.video(.ended)] + Self.filming)
    #expect(desk.live.isRecordingVideo)
  }

  @Test func `a video that fails before its first frame never shows`() async {
    let desk = Desk()
    desk.pick(.video)
    desk.videos[0].onEnd()
    await desk.settle()
    desk.videos[0].onStart(Self.started)
    await desk.settle()
    #expect(desk.events == [.video(.picked), .video(.ended)])
  }

  @Test func `a video whose save fails ends once, however often it reports its end`() async {
    let desk = Desk()
    await desk.film()
    for _ in 0..<2 {
      desk.videos[0].onEnd()
      await desk.settle()
    }
    #expect(desk.events == Self.filming + [.video(.ended)])
    #expect(!desk.live.isRecordingVideo)
  }

  @Test func `a row's trash takes its file out of the session`() {
    let desk = Desk()
    desk.live.perform(.remove(fileName: "a"))
    #expect(desk.removed == ["a"])
  }
}
