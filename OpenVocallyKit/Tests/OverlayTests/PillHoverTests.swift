import AppKit
import DesignSystem
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// What is lit under the pointer, read from the pixels of the real host's panel.
  @MainActor struct PillHoverTests {
    typealias Pointer = PillPointerTests
    typealias Desk = PillHostTests.Desk

    /// The longest highlight and the list's close-up are over by then.
    nonisolated static let settled = Duration.milliseconds(400)
    nonisolated static let row: CGFloat = 40
    nonisolated static let padding: CGFloat = 6

    /// The list opened by a pointer that rests in the middle of the drop, over its first row.
    struct OpenList {
      let desk: Desk
      let frame: CGRect

      @MainActor init(rows: Int) async throws {
        desk = try await Pointer.desk([PillTests.shots(rows)])
        let drop = try #require(try Pointer.shapes(desk).drop)
        try Pointer.move(desk, to: CGPoint(x: drop.midX, y: drop.midY))
        try await Task.sleep(for: Pointer.rest)
        frame = try #require(try Pointer.shapes(desk).drop)
        try #require(frame.width > 100)
      }

      func text(_ row: Int) -> CGPoint { CGPoint(x: frame.minX + 90, y: middle(row)) }
      func trash(_ row: Int) -> CGPoint { CGPoint(x: frame.maxX - 25, y: middle(row)) }
      private func middle(_ row: Int) -> CGFloat {
        frame.minY + padding + PillHoverTests.row * (CGFloat(row) + 0.5)
      }

      @MainActor func move(to point: CGPoint) async throws {
        try Pointer.move(desk, to: point)
        try await Task.sleep(for: settled)
      }

      /// The light rows, from the empty strip above each trash, and the rows whose trash is red.
      @MainActor func lit(_ rows: Int, scrolledBy offset: CGFloat = 0) throws -> (rows: [Int], trash: [Int]) {
        let image = try PillStageRig.capture(try #require(desk.host.windows[1]))
        let shown = (0..<rows).filter {
          trash($0).y - offset > frame.minY && trash($0).y - offset < frame.maxY
        }
        let light = shown.filter { row in
          color(image, CGPoint(x: frame.maxX - 45, y: middle(row) - 14 - offset)).brightnessComponent > 0.05
        }
        let red = shown.filter { row in
          let middle = trash(row)
          return stride(from: -8.0, through: 8, by: 0.5).contains { step in
            let color = color(image, CGPoint(x: middle.x + step, y: middle.y - offset + 2))
            return color.redComponent - color.blueComponent > 0.3
          }
        }
        return (light, red)
      }
    }

    static func color(_ image: NSBitmapImageRep, _ point: CGPoint) -> NSColor {
      let color = image.colorAt(x: Int(point.x * 2), y: Int(point.y * 2))?.usingColorSpace(.deviceRGB)
      return color ?? .black
    }

    @Test func `a row that opens under a resting pointer is lit, and then the row and trash it moves to`()
      async throws
    {
      let list = try await OpenList(rows: 3)
      #expect(try list.lit(3) == ([0], []))
      try await list.move(to: list.text(1))
      #expect(try list.lit(3) == ([1], []))
      try await list.move(to: list.trash(1))
      #expect(try list.lit(3) == ([1], [1]))
      try await list.move(to: list.text(1))
      #expect(try list.lit(3) == ([1], []))
    }

    @Test func `a row is lit again after a fast leave and a return on another one`() async throws {
      let list = try await OpenList(rows: 3)
      try await list.move(to: list.text(0))
      try Pointer.move(list.desk, to: CGPoint(x: 5, y: 5))
      try await Task.sleep(for: .milliseconds(60))
      try await list.move(to: list.text(2))
      #expect(try list.lit(3) == ([2], []))
      try await list.move(to: list.text(0))
      #expect(try list.lit(3) == ([0], []))
      var requests: [CaptureRequest] = []
      list.desk.host.onCaptureRequest = { requests.append($0) }
      try Pointer.click(list.desk, at: list.trash(0))
      try await Task.sleep(for: .milliseconds(100))
      #expect(requests == [.remove(fileName: "0")])
    }

    /// The next row takes the place of the removed one, under a pointer that rests.
    @Test(arguments: [50, 120, 300])
    func `a double click on a row's trash removes one capture`(gap: Int) async throws {
      let list = try await OpenList(rows: 3)
      let host = list.desk.host
      var left = ["0", "1", "2"]
      host.onCaptureRequest = { [weak host] in
        guard case .remove(let name) = $0 else { return }
        left.removeAll { $0 == name }
        host?.send(.captures(left.map { CaptureItem(fileName: $0) }))
      }
      try await list.move(to: list.trash(0))
      try Pointer.click(list.desk, at: list.trash(0))
      try await Task.sleep(for: .milliseconds(gap))
      try Pointer.click(list.desk, at: list.trash(0), count: 2)
      try await Task.sleep(for: Self.settled)
      #expect(left == ["1", "2"])
      try Pointer.click(list.desk, at: list.trash(0))
      try await Task.sleep(for: Self.settled)
      #expect(left == ["2"])
    }

    @Test func `the lit row follows a scroll under a resting pointer`() async throws {
      let list = try await OpenList(rows: 7)
      try await list.move(to: list.text(1))
      #expect(try list.lit(7) == ([1], []))
      let content = try #require(list.desk.host.windows[1]?.contentView)
      let scroll = try #require(Self.scrollView(in: content))
      let offset: CGFloat = 60
      scroll.contentView.scroll(to: CGPoint(x: 0, y: offset))
      scroll.reflectScrolledClipView(scroll.contentView)
      try await Task.sleep(for: Self.settled)
      try #require(scroll.contentView.bounds.minY == offset)
      let under = Int((list.text(1).y - list.frame.minY - Self.padding + offset) / Self.row)
      try #require(under > 1)
      #expect(try list.lit(7, scrolledBy: offset) == ([under], []))
    }

    static func scrollView(in view: NSView) -> NSScrollView? {
      view as? NSScrollView ?? view.subviews.lazy.compactMap(scrollView).first
    }

    @Test func `the row that takes a removed one's place is lit with its trash`() async throws {
      let list = try await OpenList(rows: 3)
      try await list.move(to: list.trash(1))
      list.desk.host.send(.captures(["0", "2"].map { CaptureItem(fileName: $0) }))
      try await Task.sleep(for: Pointer.rest)
      #expect(try list.lit(2) == ([1], [1]))
      list.desk.host.send(PillTests.shots(1))
      try await Task.sleep(for: Pointer.rest)
      #expect(try list.lit(1) == ([], []))
    }

    @Test func `from the release on the lit row stays as it is`() async throws {
      let list = try await OpenList(rows: 3)
      try await list.move(to: list.trash(0))
      list.desk.host.show(.transcribing)
      #expect(try list.lit(3) == ([0], [0]))
      try await list.move(to: list.text(2))
      #expect(try list.lit(3) == ([0], [0]))
      try await list.move(to: CGPoint(x: 5, y: 5))
      #expect(try list.lit(3) == ([0], [0]))
    }

    /// How light the pill is near its left and its right end, off every glyph.
    static func ends(_ desk: Desk, _ pill: CGRect) throws -> (left: CGFloat, right: CGFloat) {
      let image = try PillStageRig.capture(try #require(desk.host.windows[1]))
      func light(_ x: CGFloat) -> CGFloat {
        color(image, CGPoint(x: x, y: pill.minY + 5)).brightnessComponent
      }
      return (light(pill.minX + 20), light(pill.maxX - 16))
    }

    @Test func `after the trash is clicked Keep is lit under the pointer, and Discard is not`() async throws {
      let desk = try await Pointer.desk(Pointer.film)
      let pill = try #require(try Pointer.shapes(desk).pill)
      let trash = CGPoint(x: pill.maxX - OverlayMetrics.pillTrashWidth / 2, y: pill.midY)
      try Pointer.move(desk, to: trash)
      try await Task.sleep(for: Self.settled)
      try Pointer.click(desk, at: trash)
      try await Task.sleep(for: Self.settled)
      #expect(desk.host.drawings[1]?.scene.video?.face == .discardQuestion)
      let resting = try Self.ends(desk, pill)
      try Pointer.move(desk, to: CGPoint(x: pill.minX + 24, y: pill.midY))
      try await Task.sleep(for: Self.settled)
      let onDiscard = try Self.ends(desk, pill)
      try Pointer.move(desk, to: CGPoint(x: 5, y: 5))
      try await Task.sleep(for: Self.settled)
      let away = try Self.ends(desk, pill)
      #expect(resting.right > away.right + 0.03)
      #expect(resting.left == away.left)
      #expect(onDiscard.left > away.left + 0.03)
      #expect(onDiscard.right == away.right)
    }

    @Test func `the trash of the next video is dark until the pointer is on it`() async throws {
      let desk = try await Pointer.desk(Pointer.film)
      let pill = try #require(try Pointer.shapes(desk).pill)
      func rest(at x: CGFloat) async throws -> CGFloat {
        try Pointer.move(desk, to: CGPoint(x: x, y: pill.midY))
        try await Task.sleep(for: Self.settled)
        #expect(desk.host.drawings[1]?.scene.video?.face == .controls)
        return try Self.ends(desk, pill).right
      }
      let lit = try await rest(at: pill.maxX - 16)
      desk.host.send(.video(.ended))
      try Pointer.move(desk, to: CGPoint(x: 5, y: 5))
      for event in Pointer.film { desk.host.send(event) }
      #expect(desk.host.drawings[1]?.scene.video?.face == .voice)
      try await Task.sleep(for: Pointer.rest)
      let dark = try await rest(at: pill.minX + 24)
      #expect(lit > dark + 0.03)
      #expect(try await rest(at: pill.maxX - 16) == lit)
    }
  }
}
