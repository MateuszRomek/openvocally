import SwiftUI
import Testing

@testable import DesignSystem
@testable import Overlay
@testable import OverlayCore

/// What the pill's outline does from one 60 Hz frame to the next, on every edge it flows out of.
/// Nothing may appear or vanish farther from the frame before than the pill itself moved, plus
/// `allowance`. A cone that is cut off fails by its own length.
struct DripTests {
  static let allowance: CGFloat = 2
  /// The neck of a video's wider pill reaches 2.02 under a notch.
  static func allowance(width: CGFloat) -> CGFloat { width > 79 ? 2.05 : allowance }
  static let edges = [PillPlacementTests.notch, PillPlacementTests.island, PillPlacementTests.bare]

  /// The black on screen, housing included, in cells of half a point. Only the right half, since
  /// the left one mirrors it or, with a drop out, stands still.
  struct Silhouette {
    static let size = CGSize(width: 70, height: 96)
    /// The first row lies this far above the line the pill flows out of.
    static let headroom: CGFloat = 20
    private static let scale = 2
    private static let columns = Int(size.width) * scale
    private static let rows = Int(size.height) * scale

    /// Above 127 in the ink.
    private let pixels: [UInt8]

    /// `ink` shows only below `clip`, `housing` everywhere.
    init(housing: Path, ink: [Path], below clip: CGFloat, origin: CGFloat) {
      var pixels = [UInt8](repeating: 0, count: Self.columns * Self.rows)
      pixels.withUnsafeMutableBytes { bytes in
        let context = CGContext(
          data: bytes.baseAddress, width: Self.columns, height: Self.rows, bitsPerComponent: 8,
          bytesPerRow: Self.columns, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue)
        guard let context else { return }
        context.setFillColor(gray: 1, alpha: 1)
        context.translateBy(x: 0, y: CGFloat(Self.rows))
        context.scaleBy(x: CGFloat(Self.scale), y: -CGFloat(Self.scale))
        context.translateBy(x: 0, y: Self.headroom - origin)
        context.addPath(housing.cgPath)
        context.fillPath()
        context.clip(to: CGRect(x: -500, y: clip, width: 1000, height: 1000))
        for path in ink {
          context.addPath(path.cgPath)
          context.fillPath()
        }
      }
      self.pixels = pixels
    }

    /// How far the farthest point that appeared or vanished lies from the other outline.
    func change(to next: Silhouette) -> CGFloat { max(reach(beyond: next), next.reach(beyond: self)) }

    private func reach(beyond other: Silhouette) -> CGFloat {
      pixels.withUnsafeBufferPointer { own in
        other.pixels.withUnsafeBufferPointer { others in
          guard let ownStart = own.baseAddress, let otherStart = others.baseAddress else { return 0 }
          var farthest = 0
          for row in 0..<Self.rows {
            let start = row * Self.columns
            // Two frames differ in few rows, and only there can a cell be new.
            guard memcmp(ownStart + start, otherStart + start, Self.columns) != 0 else { continue }
            var cell = start
            while cell < start + Self.columns {
              if own[cell] > 127, others[cell] <= 127 {
                farthest = Self.nearest(to: cell - start, row, in: others, atLeast: farthest)
              }
              cell += 1
            }
          }
          return sqrt(CGFloat(farthest)) / CGFloat(Self.scale)
        }
      }
    }

    /// The squared distance from a cell to the nearest ink, or `floor` as soon as it cannot be more.
    private static func nearest(
      to column: Int, _ row: Int, in pixels: UnsafeBufferPointer<UInt8>, atLeast floor: Int
    ) -> Int {
      let cell = row * columns + column
      var nearest = columns * columns + rows * rows
      var across = 0
      while across < columns, across * across < nearest {
        let hasLeft = across <= column
        let hasRight = column + across < columns
        var down = 0
        while down < rows, down * down + across * across < nearest {
          let up = cell - down * columns
          let low = cell + down * columns
          if (row >= down && (hasLeft && pixels[up - across] > 127 || hasRight && pixels[up + across] > 127))
            || (row + down < rows
              && (hasLeft && pixels[low - across] > 127 || hasRight && pixels[low + across] > 127))
          {
            nearest = down * down + across * across
          }
          down += 1
        }
        guard nearest > floor else { return floor }
        across += 1
      }
      return nearest
    }
  }

  struct Moment {
    var emerged: CGFloat
    var width: CGFloat
    var dropOut: CGFloat = 0

    var pose: PillPose {
      PillPose(
        emerged: emerged, width: width, dropOut: dropOut,
        dropSize: CGSize(width: OverlayMetrics.pillHeight, height: OverlayMetrics.pillHeight))
    }
  }

  static func silhouette(_ moment: Moment, on placement: PillPlacement) -> Silhouette {
    let pose = moment.pose.fitted(to: placement)
    let top = placement.top(emerged: pose.emerged)
    let canvas = CGRect(x: -100, y: 0, width: 200, height: Silhouette.size.height)
    var housing = Path(CGRect(x: canvas.minX, y: placement.origin - 20, width: canvas.width, height: 20))
    if placement.housing == .island {
      let height = placement.origin - placement.hiddenTop
      housing = Path(
        roundedRect: CGRect(
          x: -placement.housingWidth / 2, y: placement.hiddenTop, width: placement.housingWidth,
          height: height),
        cornerRadius: height / 2)
    }
    return Silhouette(
      housing: housing,
      ink: [
        PillShape(pose: pose).path(in: canvas.offsetBy(dx: 0, dy: top)),
        EdgeNeck(pillTop: top, pillWidth: pose.width, placement: placement).path(in: canvas),
      ], below: placement.clipTop, origin: placement.origin)
  }

  /// The largest change between two moments that the pill's own movement does not explain.
  static func excess(_ moments: [Moment], on placement: PillPlacement) -> CGFloat {
    let silhouettes = moments.map { silhouette($0, on: placement) }
    var largest: CGFloat = 0
    for index in moments.indices.dropFirst() {
      let (old, new) = (
        moments[index - 1].pose.fitted(to: placement), moments[index].pose.fitted(to: placement)
      )
      let moved = hypot(
        placement.top(emerged: new.emerged) - placement.top(emerged: old.emerged),
        max((new.width - old.width).magnitude / 2, (new.drop.maxX - old.drop.maxX).magnitude))
      largest = max(largest, silhouettes[index - 1].change(to: silhouettes[index]) - moved)
    }
    return largest
  }

  /// A spring that keeps its velocity when its target changes, as SwiftUI's does.
  struct Runner {
    private(set) var value: CGFloat
    private var velocity: CGFloat = 0

    init(_ value: CGFloat) { self.value = value }

    mutating func run(to target: CGFloat, _ motion: Motion, frames: Int) -> [CGFloat] {
      let spring = motion.flow ?? Spring()
      let (from, speed) = (value - target, velocity)
      return (1...frames).map { frame in
        let time = Double(frame) / 60
        velocity = spring.velocity(fromValue: from, toValue: 0, initialVelocity: speed, time: time)
        value = target + spring.value(fromValue: from, toValue: 0, initialVelocity: speed, time: time)
        return value
      }
    }
  }

  struct Pill {
    let placement: PillPlacement
    var emerged = Runner(0)
    var restingWidth: CGFloat = 79
    var width = Runner(36)

    mutating func run(shown: Bool, frames: Int) -> [Moment] {
      zip(
        emerged.run(to: shown ? 1 : 0, shown ? placement.enter : placement.exit, frames: frames),
        width.run(to: shown ? restingWidth : 36, .pillResize, frames: frames)
      ).map { Moment(emerged: $0, width: $1) }
    }
  }

  @Test(arguments: edges, [(79, nil), (79, 3), (79, 6), (79, 9), (98, nil), (98, 6)] as [(CGFloat, Int?)])
  func `nothing of the drip pops in or out, also when it turns around`(
    placement: PillPlacement, move: (width: CGFloat, turn: Int?)
  ) {
    let turn = move.turn
    var pill = Pill(placement: placement, restingWidth: move.width)
    let start = Moment(emerged: 0, width: 36)
    let moments =
      [start] + pill.run(shown: true, frames: turn ?? 40) + pill.run(shown: false, frames: turn ?? 40)
      + pill.run(shown: true, frames: 40)
    let excess = Self.excess(moments, on: placement)
    #expect(excess <= Self.allowance(width: move.width))
  }

  /// A tenth of a point at a time, so no speed and no turn can hide a jump between two frames.
  @Test(arguments: edges, [36, 79, 98] as [CGFloat])
  func `the outline follows the pill without a jump at any place`(placement: PillPlacement, width: CGFloat) {
    let travel = placement.restingTop - placement.hiddenTop
    let moments = stride(from: placement.clear * travel - 6, through: travel + 1, by: 0.1).map {
      Moment(emerged: $0 / travel, width: width)
    }
    let excess = Self.excess(moments, on: placement)
    #expect(excess <= Self.allowance(width: width))
  }

  @Test func `the drop leaves and returns without a pop, also when it turns around`() {
    for turn in [nil, 6, 12] as [Int?] {
      var drop = Runner(0)
      let outs =
        [0] + drop.run(to: 1, .dropLeave, frames: turn ?? 45)
        + drop.run(to: 0, .dropReturn, frames: turn ?? 30) + drop.run(to: 1, .dropLeave, frames: 45)
      let excess = Self.excess(
        outs.map { Moment(emerged: 1, width: 36, dropOut: $0) }, on: PillPlacementTests.bare)
      #expect(excess <= Self.allowance)
    }
  }

  @Test func `a neck joins the drop to the pill until they are 4 pt apart`() {
    var gaps: [CGFloat] = []
    for step in 0...1000 {
      let pose = Moment(emerged: 1, width: 79, dropOut: CGFloat(step) / 1000).pose
      let gap = pose.drop.minX - pose.pill.maxX
      guard gap > 0.5, gap < 4 else { continue }
      gaps.append(gap)
      let between = CGPoint(x: pose.pill.maxX + gap / 2, y: pose.pill.midY)
      let path = PillShape(pose: pose).path(in: CGRect(x: 0, y: 0, width: 0, height: 200))
      #expect(path.contains(between), "\(gap) apart")
    }
    #expect(gaps.count > 20)
  }

  @Test func `a pill at rest and a hidden one have no neck, whatever the menu bar's height`() {
    let bare = [0, 22, 24, 30, 37].map { menuBar in
      PillPlacement(
        MenuBarPlacementTests.display(width: 1920, height: 1080, menuBar: menuBar), fallbackMenuBarHeight: 24)
    }
    for placement in Self.edges + bare {
      for top in [placement.restingTop, placement.hiddenTop] {
        for width in [36, 79, 260] as [CGFloat] {
          let neck = EdgeNeck(pillTop: top, pillWidth: width, placement: placement)
          #expect(neck.path(in: CGRect(origin: .zero, size: OverlayMetrics.pillCanvas)).isEmpty)
        }
      }
    }
  }

  @Test func `no skin shows beside an island`() {
    let placement = PillPlacementTests.island
    for step in 0...200 {
      let emerged = CGFloat(step) / 160
      let width = placement.width(98, emerged: emerged)
      let neck = EdgeNeck(pillTop: placement.top(emerged: emerged), pillWidth: width, placement: placement)
        .path(in: CGRect(x: -100, y: 0, width: 200, height: 200)).boundingRect
      #expect(neck.isNull || (neck.minX >= -35.01 && neck.maxX <= 35.01), "at \(emerged)")
    }
  }

  @Test func `the pill leaves faster than it comes and rests within 0.45 s`() {
    for placement in Self.edges {
      let travel = placement.restingTop - placement.hiddenTop
      var pill = Pill(placement: placement)
      let enter = pill.run(shown: true, frames: 60)
      let exit = pill.run(shown: false, frames: 60)
      let rests = enter.lastIndex { abs($0.emerged - 1) * travel > 1 } ?? 60
      let gone = exit.lastIndex { $0.emerged * travel > placement.origin - 36 - placement.hiddenTop } ?? 60
      #expect(rests + 2 <= 27)
      #expect(gone < rests)
    }
  }
}
