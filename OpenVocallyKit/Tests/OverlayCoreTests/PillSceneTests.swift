import DictationCore
import Foundation
import Testing

@testable import OverlayCore

struct PillSceneTests {
  static let press: NotchEvent = .dictation(.starting(.toggle))
  static let recording: NotchEvent = .dictation(.recording(.toggle))
  static let started = Date(timeIntervalSince1970: 100)

  static func shots(_ count: Int) -> [CaptureItem] {
    (0..<count).map { CaptureItem(fileName: "\($0).png") }
  }

  static let clip = CaptureItem(fileName: "clip.mp4", video: .seconds(4))

  static func dictating(_ events: NotchEvent...) -> PillRig {
    var rig = PillRig()
    for event in [press, recording] + events { rig.send(event) }
    return rig
  }

  static func filming(_ events: NotchEvent...) -> PillRig {
    var rig = dictating(.video(.picked), .video(.started(firstFrameAt: started)))
    for event in events { rig.send(event) }
    return rig
  }

  @Test func `the drop leaves with the first capture and returns with the last`() {
    var rig = Self.dictating()
    var counts: [Int?] = [rig.scene.drop?.captures.count]
    for count in [1, 2, 3, 2, 1, 0, 1] {
      rig.send(.captures(Self.shots(count)))
      counts.append(rig.scene.drop?.captures.count)
    }
    #expect(counts == [nil, 1, 2, 3, 2, 1, nil, 1])
  }

  @Test func `only the number changes between the first capture and the last`() {
    var rig = Self.dictating(.captures(Self.shots(1)))
    let one = rig.scene
    rig.send(.captures(Self.shots(2)))
    #expect(rig.scene.strip == one.strip)
    #expect(rig.scene.form == one.form)
    #expect(rig.scene.drop?.isListOpen == false)
    #expect(rig.frames.last?.motion == .content)
  }

  @Test func `hovering the drop opens the list until the pointer has been gone for 160 ms`() {
    var rig = Self.dictating(.captures(Self.shots(2)), .hover(.drop))
    #expect(rig.scene.drop?.isListOpen == true)
    rig.send(.leave(.drop))
    rig.wait(.milliseconds(159))
    #expect(rig.scene.drop?.isListOpen == true)
    rig.wait(.milliseconds(1))
    #expect(rig.scene.drop?.isListOpen == false)
  }

  @Test func `a pointer that comes back in time keeps the list open`() {
    var rig = Self.dictating(.captures(Self.shots(2)), .hover(.drop), .leave(.drop))
    rig.wait(.milliseconds(100))
    rig.send(.hover(.drop))
    rig.wait(.seconds(1))
    #expect(rig.scene.drop?.isListOpen == true)
  }

  @Test func `removing the last capture forgets the hover`() {
    var rig = Self.dictating(.captures(Self.shots(1)), .hover(.drop), .captures([]))
    #expect(rig.scene.drop == nil)
    rig.send(.captures(Self.shots(1)))
    #expect(rig.scene.drop?.isListOpen == false)
  }

  @Test func `the drop stays while the dictation is transcribed and pasted`() {
    var rig = Self.dictating(.captures(Self.shots(2)))
    for phase in [DictationPhase.stopping, .transcribing, .pasting] {
      rig.send(.dictation(phase))
      #expect(rig.scene.drop?.captures.count == 2)
    }
  }

  @Test func `from the release to the paste nothing changes the drop`() {
    var rig = Self.dictating(.captures(Self.shots(2)), .hover(.drop), .leave(.drop))
    rig.send(.dictation(.transcribing), after: .milliseconds(100))
    let released = (rig.scene, rig.frames.count)
    #expect(released.0.drop?.isListOpen == true)
    rig.wait(.seconds(1))
    for event in [.captures(Self.shots(3)), .leave(.drop), .hover(.pill), .captures([])] as [NotchEvent] {
      rig.send(event, after: .milliseconds(50))
    }
    rig.wait(.seconds(1))
    #expect(rig.scene == released.0)
    #expect(rig.frames.count == released.1)
  }

  @Test func `a pointer that leaves during the wait does not hover the next dictation`() {
    var rig = Self.filming(.hover(.pill), .dictation(.transcribing), .leave(.pill), .dictation(.complete))
    for event in [Self.press, Self.recording, .video(.picked), .video(.started(firstFrameAt: Self.started))] {
      rig.send(event)
    }
    #expect(rig.scene.video?.face == .voice)
  }

  @Test func `the pill takes the pointer only while there is something to press`() {
    var rig = Self.dictating()
    #expect(!rig.scene.takesPointer)
    rig.send(.captures(Self.shots(1)))
    #expect(rig.scene.takesPointer)
    rig.send(.captures([]))
    #expect(!rig.scene.takesPointer)
    rig.send(.video(.picked))
    rig.send(.video(.started(firstFrameAt: Self.started)))
    #expect(rig.scene.takesPointer)
    rig.send(.captures(Self.shots(1)))
    for phase in [DictationPhase.stopping, .transcribing, .pasting, .complete, .idle] {
      rig.send(.dictation(phase))
      #expect(!rig.scene.takesPointer)
    }
  }

  @Test(arguments: [
    DictationPhase.complete, .failed(.noSpeech), .failed(.aborted), .idle,
    .awaitingManualPaste(until: HostTime(ticks: 9_000_000_000)),
  ])
  func `the end of the dictation takes the drop and the video back`(phase: DictationPhase) {
    var rig = Self.filming(.captures(Self.shots(2)))
    rig.send(.dictation(phase))
    #expect(rig.scene.drop == nil)
    #expect(rig.scene.video == nil)
    rig.send(.captures(Self.shots(3)))
    #expect(rig.scene.drop == nil)
  }

  @Test func `a video shows from its first frame, not from its pick`() {
    var rig = Self.dictating(.video(.picked))
    #expect(rig.scene.video == nil)
    rig.send(.video(.started(firstFrameAt: Self.started)))
    #expect(rig.scene.video == VideoScene(firstFrameAt: Self.started, face: .voice))
  }

  /// A press whose microphone is still starting `delay` later, when a video is picked.
  static func picking(after delay: Duration) -> PillRig {
    var rig = PillRig()
    rig.send(press)
    rig.send(.video(.picked), after: delay)
    return rig
  }

  @Test(arguments: [Duration.milliseconds(100), .milliseconds(900)])
  func `a video picked before the microphone records shows from its first frame`(delay: Duration) {
    var rig = Self.picking(after: delay)
    #expect(rig.scene.video == nil)
    rig.send(Self.recording, after: .milliseconds(200))
    #expect(rig.scene.video == nil)
    rig.send(.video(.started(firstFrameAt: Self.started)), after: .milliseconds(100))
    #expect(rig.scene.form == .video)
    #expect(rig.scene.video == VideoScene(firstFrameAt: Self.started, face: .voice))
  }

  @Test(arguments: [Duration.milliseconds(100), .milliseconds(900)])
  func `a first frame before the microphone records shows the clock, then the voice`(delay: Duration) {
    var rig = Self.picking(after: delay)
    rig.send(.video(.started(firstFrameAt: Self.started)), after: .milliseconds(100))
    #expect(rig.scene.form == .video)
    #expect(rig.scene.video == VideoScene(firstFrameAt: Self.started, face: .clock))
    rig.send(Self.recording, after: .milliseconds(200))
    #expect(rig.scene.form == .video)
    #expect(rig.scene.video?.face == .voice)
    rig.send(.level(0), after: .milliseconds(800))
    #expect(rig.scene.video?.face == .clock)
  }

  @Test func `the connecting deadline leaves a video as it is`() {
    var rig = Self.picking(after: .milliseconds(100))
    rig.send(.video(.started(firstFrameAt: Self.started)), after: .milliseconds(100))
    let video = rig.scene.video
    rig.wait(.seconds(1))
    #expect(video != nil)
    #expect(rig.scene.video == video)
    #expect(rig.scene.form == .video)
    rig.send(.video(.ended))
    #expect(rig.scene.form == .connecting)
  }

  @Test func `a video has its controls and question before the microphone records`() {
    var rig = Self.picking(after: .milliseconds(900))
    rig.send(.video(.started(firstFrameAt: Self.started)))
    rig.send(.hover(.pill))
    #expect(rig.scene.video?.face == .controls)
    rig.send(.video(.trashPressed))
    #expect(rig.scene.video?.face == .discardQuestion)
    rig.send(Self.recording)
    #expect(rig.scene.video?.face == .discardQuestion)
    rig.send(.video(.ended))
    #expect(rig.scene.video == nil)
    #expect(rig.scene.form == .voice)
  }

  @Test(arguments: [DictationPhase.stopping, .transcribing, .pasting])
  func `a video picked after the recording is ignored`(phase: DictationPhase) {
    let rig = Self.dictating(
      .dictation(phase), .video(.picked), .video(.started(firstFrameAt: Self.started)))
    #expect(rig.scene.video == nil)
  }

  @Test func `a video can be the first capture`() {
    var rig = Self.filming()
    #expect(rig.scene.drop == nil)
    rig.send(.video(.ended))
    rig.send(.captures([Self.clip]))
    #expect(rig.scene.video == nil)
    #expect(rig.scene.drop?.captures == [Self.clip])
  }

  @Test func `a stopped video becomes one more capture`() {
    var rig = Self.dictating(
      .captures(Self.shots(2)), .video(.picked), .video(.started(firstFrameAt: Self.started)))
    #expect(rig.scene.drop?.captures.count == 2)
    rig.send(.video(.ended))
    rig.send(.captures(Self.shots(2) + [Self.clip]))
    #expect(rig.scene.form == .voice)
    #expect(rig.scene.drop?.captures == Self.shots(2) + [Self.clip])
  }

  @Test func `a discard, a failure or the cap ends the video and leaves the captures alone`() {
    var rig = Self.dictating(
      .captures(Self.shots(1)), .video(.picked), .video(.started(firstFrameAt: Self.started)))
    rig.send(.video(.ended))
    #expect(rig.scene.strip == .voice(.recording))
    #expect(rig.scene.video == nil)
    #expect(rig.scene.drop?.captures == Self.shots(1))
  }

  @Test func `a start reported after the end is ignored`() {
    let rig = Self.dictating(.video(.picked), .video(.ended), .video(.started(firstFrameAt: Self.started)))
    #expect(rig.scene.video == nil)
  }

  @Test func `releasing ends the video`() {
    var rig = Self.filming()
    rig.send(.dictation(.stopping))
    #expect(rig.scene.video == nil)
    #expect(rig.scene.strip == .voice(.transcribing))
  }

  @Test func `the clock replaces the voice after 800 ms of silence and speech takes it back`() {
    var rig = Self.filming(.level(0.6))
    rig.send(.level(NotchCore.speechThreshold), after: .milliseconds(799))
    #expect(rig.scene.video?.face == .voice)
    rig.send(.level(NotchCore.speechThreshold), after: .milliseconds(1))
    #expect(rig.scene.video?.face == .clock)
    rig.send(.level(NotchCore.speechThreshold + 0.01), after: .milliseconds(50))
    #expect(rig.scene.video?.face == .voice)
  }

  @Test func `a video that starts in silence shows the clock at once`() {
    var rig = Self.dictating()
    rig.send(.level(0), after: .milliseconds(800))
    rig.send(.video(.picked))
    rig.send(.video(.started(firstFrameAt: Self.started)))
    #expect(rig.scene.video?.face == .clock)
  }

  @Test func `silence without a video draws nothing new`() {
    var rig = Self.dictating()
    let before = rig.frames.count
    for _ in 0..<40 { rig.send(.level(0), after: .milliseconds(50)) }
    #expect(rig.frames.count == before)
  }

  @Test func `hovering a recording offers Stop and the trash, even in silence`() {
    var rig = Self.filming()
    rig.send(.level(0), after: .seconds(1))
    rig.send(.hover(.pill))
    #expect(rig.scene.video?.face == .controls)
    rig.send(.leave(.pill))
    rig.wait(.milliseconds(160))
    #expect(rig.scene.video?.face == .clock)
  }

  @Test func `hovering the pill without a video changes nothing`() {
    var rig = Self.dictating()
    let before = rig.scene
    rig.send(.hover(.pill))
    #expect(rig.scene == before)
  }

  @Test func `the pointer can enter the drop before it leaves the pill`() {
    var rig = Self.filming(.captures(Self.shots(1)), .hover(.pill), .hover(.drop), .leave(.pill))
    rig.wait(.seconds(1))
    #expect(rig.scene.drop?.isListOpen == true)
    #expect(rig.scene.video?.face == .voice)
  }

  @Test func `the trash asks, and the question outlives the hover`() {
    var rig = Self.filming(.hover(.pill), .video(.trashPressed), .leave(.pill))
    rig.wait(.seconds(1))
    #expect(rig.scene.video?.face == .discardQuestion)
    rig.send(.video(.keepPressed))
    #expect(rig.scene.video?.face == .voice)
  }

  @Test func `the next video does not open on the last one's question`() {
    let rig = Self.filming(
      .video(.trashPressed), .video(.ended), .video(.picked), .video(.started(firstFrameAt: Self.started)))
    #expect(rig.scene.video?.face == .voice)
  }

  @Test func `the width changes once when a video starts and once when it ends`() {
    var rig = Self.dictating(.video(.picked), .video(.started(firstFrameAt: Self.started)), .level(0.6))
    rig.send(.level(0), after: .seconds(1))
    let rest: [NotchEvent] = [
      .hover(.pill), .video(.trashPressed), .video(.keepPressed), .captures(Self.shots(1)), .video(.ended),
      .captures(Self.shots(1) + [Self.clip]),
    ]
    for event in rest { rig.send(event) }
    var forms: [PillForm] = []
    for frame in rig.frames where frame.scene.form != forms.last { forms.append(frame.scene.form) }
    #expect(forms == [.voice, .video, .voice])
  }

  @Test func `a press during the check starts a clean dictation in one frame`() {
    var rig = Self.filming(.captures(Self.shots(2)), .dictation(.complete))
    #expect(rig.scene.form == .check)
    let before = rig.frames.count
    rig.send(Self.press, after: .milliseconds(50))
    #expect(rig.scene == NotchScene(strip: .voice(.starting)))
    #expect(rig.frames.count == before + 1)
  }

  @Test(
    arguments: [
      ([], .hidden), ([press], .voice), ([recording], .voice), ([.dictation(.transcribing)], .voice),
      ([.dictation(.pasting)], .voice), ([.dictation(.complete)], .check),
      ([.dictation(.failed(.noSpeech))], .notice),
      ([.dictation(.awaitingManualPaste(until: HostTime(ticks: 9_000_000_000)))], .notice),
      ([recording, .dictation(.failed(.aborted))], .hidden),
    ] as [([NotchEvent], PillForm)])
  func `every phase has its form`(events: [NotchEvent], form: PillForm) {
    var rig = PillRig()
    for event in events { rig.send(event) }
    #expect(rig.scene.form == form)
  }

  @Test func `a slow microphone gets its own form until it records`() {
    var rig = PillRig()
    rig.send(Self.press)
    rig.wait(.milliseconds(300))
    #expect(rig.scene.form == .connecting)
    rig.send(Self.recording)
    #expect(rig.scene.form == .voice)
  }

  @Test func `captures and video follow the pointer to another display, the hover does not`() {
    var rig = Self.filming(.captures(Self.shots(2)), .hover(.drop))
    rig.send(.pointer(movedOnto: DisplayID(rawValue: 2)))
    let moved = rig.frames.suffix(2)
    #expect(moved.first { $0.display == 1 }?.scene == .hidden)
    let scene = moved.first { $0.display == 2 }?.scene
    #expect(scene?.drop?.captures.count == 2)
    #expect(scene?.drop?.isListOpen == false)
    #expect(scene?.video?.firstFrameAt == Self.started)
  }
}

/// Plays the host: owns the clock and delivers every due tick before the next event.
struct PillRig {
  struct Frame {
    let display: UInt32
    let scene: NotchScene
    let motion: MotionCue
  }

  private var core = NotchCore()
  private var now = HostTime(ticks: 1_000_000_000)
  private(set) var frames: [Frame] = []

  var scene: NotchScene { core.scene }

  init() {
    send(.displays(withMenuBar: [DisplayID(rawValue: 1), DisplayID(rawValue: 2)]))
    send(.pointer(movedOnto: DisplayID(rawValue: 1)))
  }

  mutating func send(_ event: NotchEvent, after delay: Duration = .zero) {
    wait(delay)
    deliver(event)
  }

  mutating func wait(_ delay: Duration) {
    let target = now.advanced(by: delay)
    while let deadline = core.nextDeadline, deadline <= target {
      now = deadline
      deliver(.tick)
    }
    now = target
  }

  private mutating func deliver(_ event: NotchEvent) {
    for (display, frame) in core.send(event, at: now).frames {
      frames.append(Frame(display: display.rawValue, scene: frame.scene, motion: frame.motion))
    }
  }
}
