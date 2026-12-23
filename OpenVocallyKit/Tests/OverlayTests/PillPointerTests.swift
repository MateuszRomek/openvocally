import AppKit
import DictationCore
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// The real host on displays far outside the desktop, with a pointer that only these tests move.
  /// Clicks go straight to the panel, so nothing is posted to the system.
  @MainActor struct PillPointerTests {
    typealias Desk = NotchHostTests.Desk

    static let recording = NotchEvent.dictation(.recording(.toggle))
    static let film: [NotchEvent] = [.video(.picked), .video(.started(firstFrameAt: .now))]
    static let displays = [Desk.notch, Desk.island, Desk.bare]
    static let rest = Duration.milliseconds(900)

    static func desk(on display: OverlayDisplay = Desk.notch, _ events: [NotchEvent]) async throws -> Desk {
      let desk = Desk()
      desk.point(at: display)
      desk.host.show(.recording(.toggle))
      for event in events { desk.host.send(event) }
      try await Task.sleep(for: rest)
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

    static func click(_ desk: Desk, at point: CGPoint) throws {
      try move(desk, to: point)
      let panel = try #require(desk.host.windows[Desk.notch.id])
      #expect(!panel.ignoresMouseEvents)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: CGPoint(x: point.x, y: panel.frame.height - point.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0))
        panel.sendEvent(event)
      }
    }

    @Test(arguments: [0, 1, 2], [false, true])
    func `a panel takes the pointer on the drawn shapes alone`(display index: Int, reduceMotion: Bool)
      async throws
    {
      let display = Self.displays[index]
      let desk = Desk(reduceMotion: reduceMotion)
      desk.point(at: display)
      desk.host.show(.recording(.toggle))
      for event in [PillTests.shots(3)] + Self.film { desk.host.send(event) }
      try await Task.sleep(for: Self.rest)
      let panel = try #require(desk.host.windows[display.id])
      let shapes = try Self.shapes(desk, on: display)
      let pill = try #require(shapes.pill)
      let drop = try #require(shapes.drop)
      func takes(_ point: CGPoint) throws -> Bool {
        try Self.move(desk, to: point, on: display)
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
      try await Task.sleep(for: Self.rest)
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
      let desk = try await Self.desk(on: display, [PillTests.shots(1)])
      let drop = try #require(try Self.shapes(desk, on: display).drop)
      let panel = try #require(desk.host.windows[display.id])
      let middle = CGPoint(x: drop.midX, y: drop.midY)
      var seen: Set<Bool> = []
      func watch() async throws {
        for _ in 0..<45 {
          try await Task.sleep(for: .milliseconds(10))
          let isOn = try Self.shapes(desk, on: display).target(at: middle) != nil
          #expect(panel.ignoresMouseEvents == !isOn)
          seen.insert(isOn)
        }
      }
      try Self.move(desk, to: middle, on: display)
      desk.host.send(PillTests.shots(0))
      #expect(panel.ignoresMouseEvents)
      desk.host.send(Self.film[0])
      desk.host.send(Self.film[1])
      try await watch()
      desk.host.send(PillTests.shots(1))
      try await watch()
      #expect(seen == [true, false])
    }

    @Test func `the pointer opens the list and closes it, without a click`() async throws {
      let desk = try await Self.desk([PillTests.shots(2)])
      let drop = try #require(try Self.shapes(desk).drop)
      try Self.move(desk, to: CGPoint(x: drop.midX, y: drop.midY))
      #expect(desk.host.drawings[1]?.scene.drop?.isListOpen == true)
      try Self.move(desk, to: CGPoint(x: 5, y: 5))
      try await Task.sleep(for: NotchCore.hoverGrace + .milliseconds(60))
      #expect(desk.host.drawings[1]?.scene.drop?.isListOpen == false)
    }

    @Test func `the pointer is noticed without a mouse event within a few hundredths of a second`()
      async throws
    {
      let desk = try await Self.desk([PillTests.shots(2)])
      let drop = try #require(try Self.shapes(desk).drop)
      let frame = try #require(desk.host.windows[1]).frame
      desk.pointer = CGPoint(x: frame.minX + drop.midX, y: frame.maxY - drop.midY)
      try await Task.sleep(for: .milliseconds(400))
      #expect(desk.host.drawings[1]?.scene.drop?.isListOpen == true)
    }

    @Test func `a drag that crosses the pill stays with its own window`() async throws {
      let desk = try await Self.desk([PillTests.shots(2)] + Self.film)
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
      let desk = try await Self.desk(Self.film)
      var requests: [CaptureRequest] = []
      desk.host.onCaptureRequest = { requests.append($0) }
      let pill = try #require(try Self.shapes(desk).pill)
      let trash = CGPoint(x: pill.maxX - OverlayMetrics.pillTrashWidth / 2, y: pill.midY)
      let left = CGPoint(x: pill.minX + 24, y: pill.midY)
      var face: VideoScene.Face? { desk.host.drawings[1]?.scene.video?.face }
      func click(_ point: CGPoint) async throws {
        try Self.click(desk, at: point)
        try await Task.sleep(for: .milliseconds(100))
      }
      try Self.move(desk, to: left)
      try await click(left)
      #expect(requests == [.stopVideo])
      try await click(trash)
      #expect(face == .discardQuestion)
      #expect(requests == [.stopVideo])
      try await click(trash)
      #expect(face == .controls)
      try await click(trash)
      try await click(left)
      #expect(requests == [.stopVideo, .discardVideo])
      #expect(desk.host.windows[1]?.isKeyWindow == false)
    }

    @Test func `the pointer is watched only while there is something to press`() async throws {
      let desk = Desk()
      #expect(!desk.host.isWatchingPointer)
      desk.host.show(.recording(.toggle))
      #expect(!desk.host.isWatchingPointer)
      desk.host.send(PillTests.shots(1))
      #expect(desk.host.isWatchingPointer)
      try await Task.sleep(for: Self.rest)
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
      let desk = try await Self.desk([])
      let pill = try #require(try Self.shapes(desk).pill)
      try Self.move(desk, to: CGPoint(x: pill.midX, y: pill.midY))
      for event in Self.film { desk.host.send(event) }
      #expect(desk.host.drawings[1]?.scene.video?.face == .controls)
    }

    @Test func `the panel sits above the capture overlay`() throws {
      let panel = try #require(Desk().host.windows[1])
      #expect(panel.level > NonActivatingPanel.overlay(size: .zero).level)
    }

    @Test func `a capture's thumbnail is loaded when it arrives, and none after the release`() async throws {
      let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
      defer { try? FileManager.default.removeItem(at: file) }
      let image = try PillShots.capture(try #require(Desk().host.windows[1]))
      try #require(image.representation(using: .png, properties: [:])).write(to: file)
      func item(_ name: String) -> CaptureItem { CaptureItem(fileName: name, file: file) }
      let desk = try await Self.desk([.captures([item("a")])])
      #expect(Set(desk.host.images.keys) == ["a"])
      desk.host.send(.captures([item("a"), item("b")]))
      desk.host.show(.transcribing)
      desk.host.send(.captures([item("a"), item("b"), item("c")]))
      try await Task.sleep(for: .milliseconds(300))
      #expect(Set(desk.host.images.keys) == ["a"])
    }

    @Test func `the images go with the pill, once it is out of sight`() async throws {
      let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
      defer { try? FileManager.default.removeItem(at: file) }
      let image = try PillShots.capture(try #require(Desk().host.windows[1]))
      try #require(image.representation(using: .png, properties: [:])).write(to: file)
      let desk = try await Self.desk([.captures([CaptureItem(fileName: "a", file: file)])])
      desk.host.show(.idle)
      #expect(!desk.host.images.isEmpty)
      try await Task.sleep(for: Self.rest)
      #expect(desk.host.images.isEmpty)
    }

    /// What was still on its way at the release.
    static let underway: [(name: String, first: [NotchEvent], last: NotchEvent)] = [
      ("the drop", [], PillTests.shots(1)),
      ("the list", [PillTests.shots(3)], .hover(.drop)),
    ]

    @Test(arguments: 0..<2, [20, 60])
    func `a paste right after the release starts from what stood still`(index: Int, before: Int) async throws
    {
      let desk = try await Self.desk(Self.underway[index].first)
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

    /// Tells the panel's view what AppKit reports of a pointer, which SwiftUI turns into hovers.
    static func report(_ type: NSEvent.EventType, at point: CGPoint, to desk: Desk) throws {
      let panel = try #require(desk.host.windows[Desk.notch.id])
      let view = try #require(panel.contentView)
      let area = try #require(view.trackingAreas.first { $0.owner === view })
      let event = try #require(
        NSEvent.enterExitEvent(
          with: type, location: CGPoint(x: point.x, y: panel.frame.height - point.y), modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
          eventNumber: 0, trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()),
          userData: nil))
      if type == .mouseEntered { view.mouseEntered(with: event) } else { view.mouseExited(with: event) }
    }

    /// How light each spot of the panel is, once a highlight has faded in or out.
    static func light(_ desk: Desk, at points: [CGPoint]) async throws -> [CGFloat] {
      try await Task.sleep(for: .milliseconds(250))
      let image = try PillShots.capture(try #require(desk.host.windows[Desk.notch.id]))
      return try points.map {
        try #require(image.colorAt(x: Int($0.x * 2), y: Int($0.y * 2))).greenComponent
      }
    }

    /// A panel that lets the pointer go may hear of the next arrival without ever hearing of the exit.
    @Test func `one row is lit after the pointer left the list and came back to another`() async throws {
      let desk = try await Self.desk([PillTests.shots(3), .hover(.drop)])
      let list = try #require(try Self.shapes(desk).drop)
      let rows = [0, 1, 2].map { CGPoint(x: list.maxX - 45, y: list.minY + 12 + 40 * CGFloat($0)) }
      let rest = try await Self.light(desk, at: rows)
      func lit() async throws -> [Bool] { zip(try await Self.light(desk, at: rows), rest).map { $0 > $1 } }
      try Self.report(.mouseEntered, at: rows[0], to: desk)
      #expect(try await lit() == [true, false, false])
      try Self.report(.mouseEntered, at: rows[2], to: desk)
      #expect(try await lit() == [false, false, true])
      try Self.report(.mouseExited, at: CGPoint(x: 5, y: 5), to: desk)
      #expect(try await lit() == [false, false, false])
    }

    @Test func `one answer is lit after the pointer left the question and came back to the other`()
      async throws
    {
      let desk = try await Self.desk(Self.film + [.video(.trashPressed)])
      let pill = try #require(try Self.shapes(desk).pill)
      let answers = [pill.minX + 14, pill.maxX - 6].map { CGPoint(x: $0, y: pill.midY + 6) }
      let rest = try await Self.light(desk, at: answers)
      func lit() async throws -> [Bool] { zip(try await Self.light(desk, at: answers), rest).map { $0 > $1 } }
      try Self.move(desk, to: answers[0])
      try Self.report(.mouseEntered, at: answers[0], to: desk)
      #expect(try await lit() == [true, false])
      try Self.move(desk, to: CGPoint(x: 5, y: 5))
      #expect(try await lit() == [false, false])
      try Self.move(desk, to: answers[1])
      try Self.report(.mouseEntered, at: answers[1], to: desk)
      #expect(try await lit() == [false, true])
    }

    @Test func `the row under a resting pointer stays as it is at the release`() async throws {
      let desk = try await Self.desk([PillTests.shots(3), .hover(.drop)])
      let list = try #require(try Self.shapes(desk).drop)
      let trash = CGPoint(x: list.maxX - 25, y: list.minY + 26)
      let row = CGPoint(x: list.maxX - 45, y: list.minY + 12)
      let rest = try await Self.light(desk, at: [row])
      try Self.move(desk, to: trash)
      try Self.report(.mouseEntered, at: trash, to: desk)
      #expect(try await Self.light(desk, at: [row])[0] > rest[0])
      let panel = try #require(desk.host.windows[Desk.notch.id])
      func pixels() throws -> Data? { VoiceWaitTests.pixels(try PillShots.capture(panel)) }
      desk.host.show(.transcribing)
      let still = try pixels()
      try Self.report(.mouseExited, at: trash, to: desk)
      try await Task.sleep(for: .milliseconds(50))
      #expect(try pixels() == still)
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

    /// The custom actions anywhere below `root`, labelled or not.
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
      let desk = try await Self.desk([PillTests.shots(2)] + Self.film)
      Self.startAccessibility()
      try await Task.sleep(for: .milliseconds(300))
      var requests: [CaptureRequest] = []
      desk.host.onCaptureRequest = { requests.append($0) }
      func labels() throws -> [(label: String, element: AnyObject)] {
        Self.elements(try #require(desk.host.windows[1]?.contentView))
      }
      func press(_ label: String) async throws {
        let all = try labels()
        let found = try #require(all.last { $0.label == label }, "\(label) in \(all.map(\.label))")
        #expect(found.element.accessibilityPerformPress?() == true)
        try await Task.sleep(for: .milliseconds(500))
      }
      try await press("2 captures")
      #expect(desk.host.drawings[1]?.scene.drop?.isListOpen == true)
      try await press("Remove capture 2")
      let actions = Self.actions(try #require(desk.host.windows[1]?.contentView))
      let close = try #require(actions.first { $0.name == "Close list" })
      #expect(close.handler?() == true)
      try await Task.sleep(for: NotchCore.hoverGrace + .milliseconds(300))
      #expect(desk.host.drawings[1]?.scene.drop?.isListOpen == false)
      try await press("Stop recording")
      #expect(requests == [.remove(fileName: "1"), .stopVideo])
      desk.host.send(.hover(.pill))
      try await Task.sleep(for: .milliseconds(200))
      try await press("Discard recording")
      #expect(try labels().contains { $0.label == "Discard recording?" })
      try await press("Keep recording")
      #expect(desk.host.drawings[1]?.scene.video?.face == .controls)
    }
  }
}
