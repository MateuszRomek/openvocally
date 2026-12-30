import AppKit
import DesignSystem
import Testing

@testable import Overlay
@testable import OverlayCore

extension PillWindowTests {
  /// What is lit under the pointer, read from the pixels of the real host's panel.
  @MainActor @Suite(.serialized) struct PillHoverTests {
    typealias Pointer = PillPointerTests
    typealias Desk = PillHostTests.Desk

    /// How long to look for what must not happen. The longest highlight would show by then.
    nonisolated static let settled = Duration.milliseconds(400)
    nonisolated static let row: CGFloat = 40
    nonisolated static let padding: CGFloat = 6

    /// The list opened by a pointer that rests in the middle of the drop, over its first row.
    struct OpenList {
      let desk: Desk
      let frame: CGRect

      @MainActor init(rows: Int) throws {
        desk = Pointer.desk([PillTests.shots(rows)])
        let drop = try #require(try Pointer.shapes(desk).drop)
        try PillStageRig.atRest { [desk] in
          try Pointer.move(desk, to: CGPoint(x: drop.midX, y: drop.midY))
        }
        frame = try #require(try Pointer.shapes(desk).drop)
        try #require(frame.width > 100)
      }

      func text(_ row: Int) -> CGPoint { CGPoint(x: frame.minX + 90, y: middle(row)) }
      func trash(_ row: Int) -> CGPoint { CGPoint(x: frame.maxX - 25, y: middle(row)) }
      private func middle(_ row: Int) -> CGFloat {
        frame.minY + padding + PillHoverTests.row * (CGFloat(row) + 0.5)
      }

      @MainActor func move(to point: CGPoint) throws { try Pointer.move(desk, to: point) }

      /// Waits until these rows alone are light and these trashes alone red.
      @MainActor func expectLit(
        _ light: [Int], trash: [Int] = [], of rows: Int, scrolledBy offset: CGFloat = 0,
        sourceLocation: SourceLocation = #_sourceLocation
      ) async throws {
        try await PillStageRig.until("lit: \(light), red: \(trash)", sourceLocation: sourceLocation) {
          try lit(rows, scrolledBy: offset) == (light, trash)
        }
      }

      @MainActor func rest() async throws {
        try await PillStageRig.until("the list is at rest") { try desk.isAtRest(on: Desk.notch) }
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
      let list = try OpenList(rows: 3)
      try await list.expectLit([0], of: 3)
      try list.move(to: list.text(1))
      try await list.expectLit([1], of: 3)
      try list.move(to: list.trash(1))
      try await list.expectLit([1], trash: [1], of: 3)
      try list.move(to: list.text(1))
      try await list.expectLit([1], of: 3)
    }

    @Test func `a row is lit again after a fast leave and a return on another one`() async throws {
      let list = try OpenList(rows: 3)
      try list.move(to: list.text(0))
      try await list.expectLit([0], of: 3)
      try list.move(to: CGPoint(x: 5, y: 5))
      // Without an await the list cannot close before the pointer is back, however slow the machine is.
      #expect(try list.lit(3) == ([], []))
      try list.move(to: list.text(2))
      try await list.expectLit([2], of: 3)
      try list.move(to: list.text(0))
      try await list.expectLit([0], of: 3)
      var requests: [CaptureRequest] = []
      list.desk.host.onCaptureRequest = { requests.append($0) }
      try Pointer.click(list.desk, at: list.trash(0))
      try await PillStageRig.until("the trash is heard") { !requests.isEmpty }
      #expect(requests == [.remove(fileName: "0")])
    }

    /// The next row takes the place of the removed one, under a pointer that rests.
    @Test(arguments: [50, 120, 300])
    func `a double click on a row's trash removes one capture`(gap: Int) async throws {
      let list = try OpenList(rows: 3)
      let host = list.desk.host
      var left = ["0", "1", "2"]
      host.onCaptureRequest = { [weak host] in
        guard case .remove(let name) = $0 else { return }
        left.removeAll { $0 == name }
        host?.send(.captures(left.map { CaptureItem(fileName: $0) }))
      }
      try list.move(to: list.trash(0))
      try await list.expectLit([0], trash: [0], of: 3)
      try Pointer.click(list.desk, at: list.trash(0))
      try await Task.sleep(for: .milliseconds(gap))
      try Pointer.click(list.desk, at: list.trash(0), count: 2)
      try await Task.sleep(for: Self.settled)
      #expect(left == ["1", "2"])
      // The row that closes the gap has a trash only once it is under the pointer.
      try await list.expectLit([0], trash: [0], of: 2)
      try Pointer.click(list.desk, at: list.trash(0))
      try await PillStageRig.until("the next click removes one more") { left == ["2"] }
    }

    @Test func `the lit row follows a scroll under a resting pointer`() async throws {
      let list = try OpenList(rows: 7)
      try list.move(to: list.text(1))
      try await list.expectLit([1], of: 7)
      let content = try #require(list.desk.host.windows[1]?.contentView)
      let scroll = try #require(Self.scrollView(in: content))
      let offset: CGFloat = 60
      scroll.contentView.scroll(to: CGPoint(x: 0, y: offset))
      scroll.reflectScrolledClipView(scroll.contentView)
      try #require(scroll.contentView.bounds.minY == offset)
      let under = Int((list.text(1).y - list.frame.minY - Self.padding + offset) / Self.row)
      try #require(under > 1)
      try await list.expectLit([under], of: 7, scrolledBy: offset)
      #expect(scroll.contentView.bounds.minY == offset)
    }

    static func scrollView(in view: NSView) -> NSScrollView? {
      view as? NSScrollView ?? view.subviews.lazy.compactMap(scrollView).first
    }

    @Test func `the row that takes a removed one's place is lit with its trash`() async throws {
      let list = try OpenList(rows: 3)
      try list.move(to: list.trash(1))
      try await list.expectLit([1], trash: [1], of: 3)
      list.desk.host.send(.captures(["0", "2"].map { CaptureItem(fileName: $0) }))
      try await list.rest()
      try await list.expectLit([1], trash: [1], of: 2)
      list.desk.host.send(PillTests.shots(1))
      try await list.rest()
      try await list.expectLit([], of: 1)
    }

    @Test func `from the release on the lit row stays as it is`() async throws {
      let list = try OpenList(rows: 3)
      try list.move(to: list.trash(0))
      try await list.expectLit([0], trash: [0], of: 3)
      list.desk.host.show(.transcribing)
      #expect(try list.lit(3) == ([0], [0]))
      for point in [list.text(2), CGPoint(x: 5, y: 5)] {
        try list.move(to: point)
        try await Task.sleep(for: Self.settled)
        #expect(try list.lit(3) == ([0], [0]))
      }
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
      let asked = Pointer.desk(Pointer.film + [.video(.trashPressed)])
      let desk = Pointer.desk(Pointer.film)
      let pill = try #require(try Pointer.shapes(desk).pill)
      let dark = try Self.ends(asked, pill)
      let trash = CGPoint(x: pill.maxX - OverlayMetrics.pillTrashWidth / 2, y: pill.midY)
      try Pointer.move(desk, to: trash)
      try Pointer.click(desk, at: trash)
      try await PillStageRig.until("Keep alone is lit") {
        let ends = try Self.ends(desk, pill)
        return desk.host.drawings[1]?.scene.video?.face == .discardQuestion
          && ends.right > dark.right + 0.03 && ends.left == dark.left
      }
      try Pointer.move(desk, to: CGPoint(x: pill.minX + 24, y: pill.midY))
      try await PillStageRig.until("Discard alone is lit") {
        let ends = try Self.ends(desk, pill)
        return ends.left > dark.left + 0.03 && ends.right == dark.right
      }
      try Pointer.move(desk, to: CGPoint(x: 5, y: 5))
      try await PillStageRig.until("neither is lit") { try Self.ends(desk, pill) == dark }
    }

    @Test func `the trash of the next video is dark until the pointer is on it`() async throws {
      let desk = Pointer.desk(Pointer.film)
      let pill = try #require(try Pointer.shapes(desk).pill)
      let dark = try Self.ends(Pointer.desk(Pointer.film + [.hover(.pill)]), pill).right
      func rest(at x: CGFloat, isLit: Bool) async throws {
        try Pointer.move(desk, to: CGPoint(x: x, y: pill.midY))
        #expect(desk.host.drawings[1]?.scene.video?.face == .controls)
        try await PillStageRig.until("the trash is \(isLit ? "lit" : "dark")") {
          let light = try Self.ends(desk, pill).right
          return isLit ? light > dark + 0.03 : light == dark
        }
      }
      try await rest(at: pill.maxX - 16, isLit: true)
      desk.host.send(.video(.ended))
      try Pointer.move(desk, to: CGPoint(x: 5, y: 5))
      for event in Pointer.film { desk.host.send(event) }
      #expect(desk.host.drawings[1]?.scene.video?.face == .voice)
      try await PillStageRig.until("the pill is at rest") { try desk.isAtRest(on: Desk.notch) }
      try await rest(at: pill.minX + 24, isLit: false)
      try await Task.sleep(for: Self.settled)
      #expect(try Self.ends(desk, pill).right == dark)
      try await rest(at: pill.maxX - 16, isLit: true)
    }
  }
}
