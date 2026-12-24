import AppKit
import DictationCore
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// The real host on displays far outside the desktop, with a pointer that only these tests move.
  /// Clicks go straight to the panel, so nothing is posted to the system.
  @MainActor @Suite(.serialized) struct PillPointerTests {
    typealias Desk = PillHostTests.Desk

    static let recording = PillEvent.dictation(.recording(.toggle))
    static let film: [PillEvent] = [.video(.picked), .video(.started(firstFrameAt: .now))]
    static let displays = [Desk.notch, Desk.island, Desk.bare]

    /// A recording that has taken `events`, with its pill at rest.
    static func desk(
      on display: OverlayDisplay = Desk.notch, reduceMotion: Bool = false, _ events: [PillEvent]
    ) -> Desk {
      let desk = Desk(reduceMotion: reduceMotion)
      desk.point(at: display)
      PillStageRig.atRest {
        desk.host.show(.recording(.toggle))
        for event in events { desk.host.send(event) }
      }
      return desk
    }

    static func move(_ desk: Desk, to point: CGPoint, on display: OverlayDisplay = Desk.notch) throws {
      let frame = try #require(desk.host.windows[display.id]).frame
      desk.pointer = CGPoint(x: frame.minX + point.x, y: frame.maxY - point.y)
      desk.host.pointerMoved()
    }

    static func shapes(_ desk: Desk, on display: OverlayDisplay = Desk.notch) throws -> PillShapes {
      try #require(desk.host.shapes[display.id])
    }

    /// `count` is 2 for the second click of a double click.
    static func click(_ desk: Desk, at point: CGPoint, count: Int = 1) throws {
      try move(desk, to: point)
      let panel = try #require(desk.host.windows[Desk.notch.id])
      #expect(!panel.ignoresMouseEvents)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: CGPoint(x: point.x, y: panel.frame.height - point.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 0, clickCount: count, pressure: type == .leftMouseDown ? 1 : 0))
        panel.sendEvent(event)
      }
    }

    @Test(arguments: [0, 1, 2], [false, true])
    func `a panel takes the pointer on the drawn shapes alone`(display index: Int, reduceMotion: Bool) throws
    {
      let display = Self.displays[index]
      let desk = Self.desk(on: display, reduceMotion: reduceMotion, [PillTests.shots(3)] + Self.film)
      let panel = try #require(desk.host.windows[display.id])
      let shapes = try Self.shapes(desk, on: display)
      let pill = try #require(shapes.pill)
      let drop = try #require(shapes.drop)
      func takes(_ point: CGPoint) throws -> Bool {
        try PillStageRig.atRest { try Self.move(desk, to: point, on: display) }
        let inView = CGPoint(x: point.x, y: panel.frame.height - point.y)
        #expect((panel.contentView?.hitTest(inView) != nil) == !panel.ignoresMouseEvents)
        return !panel.ignoresMouseEvents
      }
      let through = [
        CGPoint(x: (pill.maxX + drop.minX) / 2, y: pill.midY), CGPoint(x: pill.minX + 1, y: pill.minY + 1),
        CGPoint(x: drop.maxX - 1, y: drop.maxY - 1), CGPoint(x: pill.midX, y: pill.minY - 3),
        CGPoint(x: pill.midX, y: pill.maxY + 3), CGPoint(x: 5, y: 5),
        CGPoint(x: drop.maxX + 40, y: drop.midY),
      ]
      for point in through { #expect(try !takes(point), "\(point)") }
      #expect(try takes(CGPoint(x: pill.midX, y: pill.midY)))
      #expect(try !takes(CGPoint(x: 5, y: 5)))
      #expect(try takes(CGPoint(x: drop.midX, y: drop.midY)))
      let list = try #require(try Self.shapes(desk, on: display).drop)
      #expect(list.width > 100)
      #expect(try takes(CGPoint(x: list.maxX - 20, y: list.midY)))
      #expect(try !takes(CGPoint(x: list.maxX - 1, y: list.maxY - 1)))
      #expect(!panel.isKeyWindow && !panel.canBecomeKey)
      for other in Self.displays where other.id != display.id {
        #expect(desk.host.windows[other.id]?.ignoresMouseEvents == true)
      }
    }

    @Test(arguments: [0, 1, 2])
    func `a panel follows its shapes while they move under a resting pointer`(display index: Int) async throws
    {
      let display = Self.displays[index]
      let desk = Self.desk(on: display, [PillTests.shots(1)])
      let drop = try #require(try Self.shapes(desk, on: display).drop)
      let panel = try #require(desk.host.windows[display.id])
      let middle = CGPoint(x: drop.midX, y: drop.midY)
      func watch(until end: Bool) async throws {
        try await PillStageRig.until("the drop is \(end ? "back" : "gone")") {
          let isOn = try Self.shapes(desk, on: display).target(at: middle) != nil
          #expect(panel.ignoresMouseEvents == !isOn)
          return try isOn == end && Self.shapes(desk, on: display) == desk.restingShapes(on: display)
        }
      }
      try Self.move(desk, to: middle, on: display)
      desk.host.send(PillTests.shots(0))
      desk.host.send(Self.film[0])
      desk.host.send(Self.film[1])
      try await watch(until: false)
      desk.host.send(PillTests.shots(1))
      try await watch(until: true)
    }

    @Test func `the pointer opens the list and closes it, without a click`() async throws {
      let desk = Self.desk([PillTests.shots(2)])
      let drop = try #require(try Self.shapes(desk).drop)
      try Self.move(desk, to: CGPoint(x: drop.midX, y: drop.midY))
      #expect(desk.host.drawings[1]?.scene.drop?.isListOpen == true)
      try Self.move(desk, to: CGPoint(x: 5, y: 5))
      try await PillStageRig.until("the list closes") {
        desk.host.drawings[1]?.scene.drop?.isListOpen == false
      }
    }

    @Test func `the pointer is noticed without a mouse event within a few hundredths of a second`()
      async throws
    {
      let desk = Self.desk([PillTests.shots(2)])
      let drop = try #require(try Self.shapes(desk).drop)
      let frame = try #require(desk.host.windows[1]).frame
      desk.pointer = CGPoint(x: frame.minX + drop.midX, y: frame.maxY - drop.midY)
      // Turns of the main actor, not a time: when it is held up, the watch falls behind just as far.
      for _ in 0..<40 where desk.host.drawings[1]?.scene.drop?.isListOpen == false {
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(desk.host.drawings[1]?.scene.drop?.isListOpen == true)
    }

    @Test func `a drag that crosses the pill stays with its own window`() async throws {
      let desk = Self.desk([PillTests.shots(2)] + Self.film)
      let pill = try #require(try Self.shapes(desk).pill)
      desk.isPressed = true
      try Self.move(desk, to: CGPoint(x: pill.midX, y: pill.midY))
      #expect(desk.host.windows[1]?.ignoresMouseEvents == true)
      #expect(desk.host.drawings[1]?.scene.video?.face != .controls)
      desk.isPressed = false
      desk.host.pointerMoved()
      #expect(desk.host.windows[1]?.ignoresMouseEvents == false)
      #expect(desk.host.drawings[1]?.scene.video?.face == .controls)
    }

    @Test func `clicks reach Stop, the trash, Keep and Discard`() async throws {
      let desk = Self.desk(Self.film)
      var requests: [CaptureRequest] = []
      desk.host.onCaptureRequest = { requests.append($0) }
      let pill = try #require(try Self.shapes(desk).pill)
      let trash = CGPoint(x: pill.maxX - OverlayMetrics.pillTrashWidth / 2, y: pill.midY)
      let left = CGPoint(x: pill.minX + 24, y: pill.midY)
      var face: VideoScene.Face? { desk.host.drawings[1]?.scene.video?.face }
      try Self.move(desk, to: left)
      try Self.click(desk, at: left)
      try await PillStageRig.until("Stop is heard") { requests == [.stopVideo] }
      try Self.click(desk, at: trash)
      try await PillStageRig.until("the trash asks") { face == .discardQuestion }
      #expect(requests == [.stopVideo])
      try Self.click(desk, at: trash)
      try await PillStageRig.until("Keep is heard") { face == .controls }
      try Self.click(desk, at: trash)
      try await PillStageRig.until("the trash asks again") { face == .discardQuestion }
      try Self.click(desk, at: left)
      try await PillStageRig.until("Discard is heard") { requests.count > 1 }
      #expect(requests == [.stopVideo, .discardVideo])
      #expect(desk.host.windows[1]?.isKeyWindow == false)
    }

    /// A click on Stop, on Discard or on the last capture's trash.
    static let lastPresses: [(events: [PillEvent], end: PillEvent)] = [
      (film, .video(.ended)), (film + [.video(.trashPressed)], .video(.ended)),
      ([PillTests.shots(1), .hover(.drop)], PillTests.shots(0)),
    ]

    /// Under Reduce Motion a shape is gone from under the pointer at once.
    @Test(arguments: 0..<3, [false, true])
    func `the second click of a double click stays on the pill, and the pointer goes once it leaves`(
      index: Int, reduceMotion: Bool
    ) async throws {
      let (events, end) = Self.lastPresses[index]
      let desk = Self.desk(reduceMotion: reduceMotion, events)
      let panel = try #require(desk.host.windows[1])
      let shapes = try Self.shapes(desk)
      let under = try #require(end == .video(.ended) ? shapes.pill : shapes.drop)
      let point = CGPoint(x: under.midX, y: under.midY)
      try Self.click(desk, at: point)
      desk.host.send(end)
      #expect(!panel.ignoresMouseEvents)
      try Self.move(desk, to: CGPoint(x: 5, y: 5))
      #expect(panel.ignoresMouseEvents)
      #expect(!desk.host.isWatchingPointer)
    }

    @Test func `the pointer goes to the app below once a double click is over, or at the release`()
      async throws
    {
      for isReleased in [false, true] {
        let desk = Self.desk(Self.film)
        let panel = try #require(desk.host.windows[1])
        let pill = try #require(try Self.shapes(desk).pill)
        try Self.move(desk, to: CGPoint(x: pill.midX, y: pill.midY))
        desk.host.send(.video(.ended))
        #expect(!panel.ignoresMouseEvents)
        if isReleased {
          desk.host.show(.transcribing)
        } else {
          try await PillStageRig.until("the double click is over") { panel.ignoresMouseEvents }
        }
        #expect(panel.ignoresMouseEvents)
        #expect(!desk.host.isWatchingPointer)
      }
    }

    @Test func `a video that starts right after the last one gets its controls under a resting pointer`()
      async throws
    {
      let desk = Self.desk(Self.film)
      let pill = try #require(try Self.shapes(desk).pill)
      try Self.move(desk, to: CGPoint(x: pill.midX, y: pill.midY))
      desk.host.send(.video(.ended))
      for event in Self.film { desk.host.send(event) }
      #expect(desk.host.drawings[1]?.scene.video?.face == .controls)
      try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval) + .milliseconds(100))
      #expect(desk.host.windows[1]?.ignoresMouseEvents == false)
    }

    @Test func `the pointer is watched only while there is something to press`() throws {
      let desk = Desk()
      #expect(!desk.host.isWatchingPointer)
      PillStageRig.atRest { desk.host.show(.recording(.toggle)) }
      #expect(!desk.host.isWatchingPointer)
      PillStageRig.atRest { desk.host.send(PillTests.shots(1)) }
      #expect(desk.host.isWatchingPointer)
      let drop = try #require(try Self.shapes(desk).drop)
      try Self.move(desk, to: CGPoint(x: drop.midX, y: drop.midY))
      #expect(desk.host.windows[1]?.ignoresMouseEvents == false)
      desk.host.show(.transcribing)
      #expect(!desk.host.isWatchingPointer)
      #expect(desk.host.windows[1]?.ignoresMouseEvents == true)
      desk.host.show(.complete)
      desk.host.show(.idle)
      #expect(!desk.host.isWaiting)
    }

    @Test func `a pointer that rests on the video when it starts gets its controls`() async throws {
      let desk = Self.desk([])
      let pill = try #require(try Self.shapes(desk).pill)
      try Self.move(desk, to: CGPoint(x: pill.midX, y: pill.midY))
      for event in Self.film { desk.host.send(event) }
      #expect(desk.host.drawings[1]?.scene.video?.face == .controls)
    }

    @Test func `the panel sits above the capture overlay`() throws {
      let panel = try #require(Desk().host.windows[1])
      #expect(panel.level > NonActivatingPanel.overlay(size: .zero).level)
    }

    static func picture() throws -> URL {
      let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
      let image = try PillStageRig.capture(try #require(Desk().host.windows[1]))
      try #require(image.representation(using: .png, properties: [:])).write(to: file)
      return file
    }

    @Test func `a capture's thumbnail is loaded when it arrives, and none after the release`() async throws {
      let file = try Self.picture()
      defer { try? FileManager.default.removeItem(at: file) }
      func item(_ name: String) -> CaptureItem { CaptureItem(fileName: name, file: file) }
      let desk = Self.desk([.captures([item("a")])])
      try await PillStageRig.until("the thumbnail is loaded") { Set(desk.host.images.keys) == ["a"] }
      desk.host.send(.captures([item("a"), item("b")]))
      desk.host.show(.transcribing)
      desk.host.send(.captures([item("a"), item("b"), item("c")]))
      try await Task.sleep(for: .milliseconds(300))
      #expect(Set(desk.host.images.keys) == ["a"])
    }

    @Test func `the images go with the pill, once it is out of sight`() async throws {
      let file = try Self.picture()
      defer { try? FileManager.default.removeItem(at: file) }
      let desk = Self.desk([.captures([CaptureItem(fileName: "a", file: file)])])
      try await PillStageRig.until("the thumbnail is loaded") { !desk.host.images.isEmpty }
      desk.host.show(.idle)
      #expect(!desk.host.images.isEmpty)
      try await PillStageRig.until("the images are gone") { desk.host.images.isEmpty }
      #expect(try Self.shapes(desk).drop == nil)
    }

    @Test(arguments: [DictationPhase.complete, .idle])
    func `the images go also when the next dictation starts before the pill is gone`(end: DictationPhase)
      async throws
    {
      let file = try Self.picture()
      defer { try? FileManager.default.removeItem(at: file) }
      let desk = Self.desk([.captures([CaptureItem(fileName: "a", file: file)])])
      try await PillStageRig.until("the thumbnail is loaded") { !desk.host.images.isEmpty }
      desk.host.show(.transcribing)
      desk.host.show(end)
      desk.host.show(.starting(.toggle))
      desk.host.show(.recording(.toggle))
      try await PillStageRig.until("the images are gone") { desk.host.images.isEmpty }
    }

    static let underway: [(name: String, first: [PillEvent], last: PillEvent)] = [
      ("the drop", [], PillTests.shots(1)),
      ("the list", [PillTests.shots(3)], .hover(.drop)),
    ]

    @Test(arguments: 0..<2, [20, 60])
    func `a paste right after the release starts from what stood still`(index: Int, before: Int) async throws
    {
      let desk = Self.desk(Self.underway[index].first)
      desk.host.send(Self.underway[index].last)
      try await Task.sleep(for: .milliseconds(before))
      desk.host.show(.transcribing)
      try await Task.sleep(for: .milliseconds(150))
      let still = try Self.shapes(desk)
      desk.host.show(.complete)
      let next = try Self.shapes(desk)
      func apart(_ a: CGRect?, _ b: CGRect?) -> CGFloat {
        guard let a, let b else { return a == b ? 0 : .infinity }
        return max(abs(a.minX - b.minX), abs(a.maxX - b.maxX), abs(a.maxY - b.maxY))
      }
      #expect(apart(still.pill, next.pill) < 2, "\(Self.underway[index].name)")
      #expect(apart(still.drop, next.drop) < 2, "\(Self.underway[index].name)")
    }

    /// What VoiceOver and Voice Control find in a panel, by label. SwiftUI's own nodes answer the
    /// accessibility methods without declaring the protocol.
    static func elements(_ root: AnyObject) -> [(label: String, element: AnyObject)] {
      let label = (root.accessibilityLabel?()).flatMap(\.self)
      let value =
        root.responds(to: #selector(NSView.accessibilityValue))
        ? root.perform(#selector(NSView.accessibilityValue))?.takeUnretainedValue() as? String
        : nil
      let own = [label, value].compactMap(\.self).first { !$0.isEmpty }
      let children = (root.accessibilityChildren?()).flatMap(\.self) ?? []
      return (own.map { [($0, root)] } ?? []) + children.flatMap { elements($0 as AnyObject) }
    }

    static func actions(_ root: AnyObject) -> [NSAccessibilityCustomAction] {
      let own = (root.accessibilityCustomActions?()).flatMap(\.self) ?? []
      let children = (root.accessibilityChildren?()).flatMap(\.self) ?? []
      return own + children.flatMap { actions($0 as AnyObject) }
    }

    /// SwiftUI builds its accessibility tree only once a client asks for it, as VoiceOver does.
    static func startAccessibility() {
      _ = NSApplication.shared.perform(
        NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: true),
        with: "AXEnhancedUserInterface")
    }

    @Test func `every part of the pill has a name and can be pressed`() async throws {
      let desk = Self.desk([PillTests.shots(2)] + Self.film)
      Self.startAccessibility()
      var requests: [CaptureRequest] = []
      desk.host.onCaptureRequest = { requests.append($0) }
      func labels() throws -> [(label: String, element: AnyObject)] {
        Self.elements(try #require(desk.host.windows[1]?.contentView))
      }
      func press(_ label: String, until isDone: () throws -> Bool) async throws {
        try await PillStageRig.until("\(label) is there") { try labels().contains { $0.label == label } }
        let found = try #require(try labels().last { $0.label == label })
        #expect(found.element.accessibilityPerformPress?() == true)
        try await PillStageRig.until("\(label) is done", isDone)
      }
      var drawing: PillDrawing? { desk.host.drawings[1] }
      try await press("2 captures") { drawing?.scene.drop?.isListOpen == true }
      try await press("Remove capture 2") { requests == [.remove(fileName: "1")] }
      var close: NSAccessibilityCustomAction?
      try await PillStageRig.until("the list can be closed") {
        let actions = Self.actions(try #require(desk.host.windows[1]?.contentView))
        close = actions.first { $0.name == "Close list" }
        return close != nil
      }
      #expect(close?.handler?() == true)
      try await PillStageRig.until("the list is closed") { drawing?.scene.drop?.isListOpen == false }
      try await press("Stop recording") { requests == [.remove(fileName: "1"), .stopVideo] }
      desk.host.send(.hover(.pill))
      try await press("Discard recording") { try labels().contains { $0.label == "Discard recording?" } }
      try await press("Keep recording") { drawing?.scene.video?.face == .controls }
    }
  }
}
