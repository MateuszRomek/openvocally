import CoreGraphics
import DictationCore
import OverlayCore
import Testing

private let displays: [CGDirectDisplayID: CGRect] = [
  1: CGRect(x: 0, y: 0, width: 3440, height: 1440), 2: CGRect(x: 3440, y: 0, width: 1920, height: 1080),
]
private let start = CGPoint(x: 100, y: 100)
private let end = CGPoint(x: 300, y: 250)
private let area = CaptureSelection.Target(CGRect(x: 100, y: 100, width: 200, height: 150), display: 1)

private func opened(_ keys: CaptureKey...) -> CapturePicker {
  var picker = CapturePicker()
  _ = picker.handle(.capture)
  for key in keys { _ = picker.handle(key) }
  return picker
}

extension CapturePicker {
  fileprivate mutating func drag(from start: CGPoint, to end: CGPoint) -> CaptureSelection? {
    pointerDown(at: start)
    return pointerUp(at: end, displays: displays)
  }
}

struct CapturePickerTests {
  @Test func `the Capture key then a drag takes a screenshot`() {
    var picker = CapturePicker()
    #expect(picker.handle(.capture) == .open)
    #expect(picker.drag(from: start, to: end) == CaptureSelection(mode: .screenshot, target: area))
    #expect(picker.phase == .idle)
  }

  @Test func `two presses then a drag record a video that the key stops`() {
    var picker = opened()
    #expect(picker.handle(.capture) == .show(.video))
    #expect(picker.drag(from: start, to: end) == CaptureSelection(mode: .video, target: area))
    #expect(picker.phase == .recording)
    #expect(picker.handle(.capture) == .stopVideo)
  }

  @Test func `the key opens as a screenshot right after a video`() {
    var picker = opened(.capture)
    _ = picker.drag(from: start, to: end)
    picker.reset()
    #expect(picker.handle(.capture) == .open)
    #expect(picker.phase == .picking(.screenshot))
  }

  @Test func `the key opens as a screenshot after Esc in Video`() {
    var picker = opened(.mode(.video), .close)
    #expect(picker.handle(.capture) == .open)
    #expect(picker.phase == .picking(.screenshot))
  }

  @Test func `three presses then a drag take a screenshot`() {
    var picker = opened(.capture, .capture)
    #expect(picker.drag(from: start, to: end)?.mode == .screenshot)
  }

  @Test(arguments: CaptureMode.allCases)
  func `S and V select their mode from either mode`(mode: CaptureMode) {
    for var picker in [opened(), opened(.capture)] {
      #expect(picker.handle(.mode(mode)) == .show(mode))
      #expect(picker.handle(.mode(mode)) == .show(mode))
      #expect(picker.drag(from: start, to: end)?.mode == mode)
    }
  }

  @Test func `the key during a drag switches the mode and keeps the drag`() {
    var picker = opened()
    picker.pointerDown(at: start)
    #expect(picker.handle(.capture) == .show(.video))
    #expect(picker.drag(to: end)?.area == area.rect)
    #expect(picker.pointerUp(at: end, displays: displays) == CaptureSelection(mode: .video, target: area))
  }

  @Test func `a click takes nothing and leaves the overlay up`() {
    var picker = opened(.capture)
    #expect(picker.drag(from: start, to: CGPoint(x: 102, y: 101)) == nil)
    #expect(picker.phase == .picking(.video))
    #expect(picker.drag(to: end) == nil)
    #expect(picker.drag(from: start, to: end) != nil)
  }

  @Test func `Esc closes and drops the drag`() {
    var picker = opened()
    picker.pointerDown(at: start)
    #expect(picker.handle(.close) == .close)
    #expect(picker.phase == .idle)
    #expect(picker.pointerUp(at: end, displays: displays) == nil)
  }

  @Test func `a button still down from before the overlay reopened takes nothing`() {
    var picker = opened()
    picker.pointerDown(at: start)
    _ = picker.handle(.close)
    _ = picker.handle(.capture)
    #expect(picker.pointerUp(at: end, displays: displays) == nil)
  }

  @Test func `one open takes one pick`() {
    var picker = opened()
    #expect(picker.drag(from: start, to: end) != nil)
    #expect(picker.drag(from: start, to: end) == nil)
  }

  @Test(arguments: [CaptureKey.mode(.video), .mode(.screenshot), .close])
  func `a late overlay key does nothing once it closed or a video records`(key: CaptureKey) {
    var closed = CapturePicker()
    #expect(closed.handle(key) == .none)
    #expect(closed.phase == .idle)
    var recording = opened(.capture)
    _ = recording.drag(from: start, to: end)
    #expect(recording.handle(key) == .none)
    #expect(recording.phase == .recording)
  }

  @Test func `an area is clipped to the display its drag started on`() {
    var first = opened()
    #expect(
      first.drag(from: CGPoint(x: 3300, y: 100), to: CGPoint(x: 3600, y: 200))?.target
        == .init(CGRect(x: 3300, y: 100, width: 140, height: 100), display: 1))
    var second = opened()
    #expect(
      second.drag(from: CGPoint(x: 3600, y: 300), to: CGPoint(x: 3500, y: 200))?.target
        == .init(CGRect(x: 3500, y: 200, width: 100, height: 100), display: 2))
    var outside = opened()
    #expect(outside.drag(from: CGPoint(x: -100, y: -100), to: CGPoint(x: -10, y: -10)) == nil)
  }
}
