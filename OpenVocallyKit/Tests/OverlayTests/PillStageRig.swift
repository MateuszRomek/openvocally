import AppKit
import OverlayCore
import SwiftUI
import Testing

@testable import Overlay

/// The pill's view on a stand-in stage, drawn in a window past every display.
@MainActor enum PillStageRig {
  nonisolated static let loudness: Float = 0.9

  @MainActor @Observable final class Player {
    private(set) var drawing = PillDrawing.hidden
    let meter = VoiceMeter()
    private var core = PillCore()
    private var tick: Task<Void, Never>?

    init() {
      _ = core.send(.displays(withMenuBar: [DisplayID(rawValue: 0)]), at: .now())
      _ = core.send(.pointer(movedOnto: DisplayID(rawValue: 0)), at: .now())
    }

    func send(_ event: PillEvent) {
      defer { scheduleTick() }
      guard let frame = core.send(event, at: .now()).frames[DisplayID(rawValue: 0)] else { return }
      drawing = PillDrawing(frame, after: drawing)
    }

    private func scheduleTick() {
      tick?.cancel()
      tick = core.nextDeadline.map { deadline in
        Task { [weak self] in
          try? await Task.sleep(for: max(.zero, deadline.duration(since: .now())))
          if !Task.isCancelled { self?.send(.tick) }
        }
      }
    }

    func view(reduceMotion: Bool) -> some View {
      meter.hear(PillStageRig.loudness)
      return HStack(spacing: 4) {
        ForEach(PillStage.allCases, id: \.self) { PlayerStage(player: self, stage: $0) }
      }
      .environment(meter)
      .environment(\.reduceMotionOverride, reduceMotion)
    }
  }

  struct PlayerStage: View {
    let player: Player
    let stage: PillStage

    var body: some View {
      stage.desktop
        .overlay(alignment: .top) { PillView(drawing: player.drawing, placement: stage.placement) }
        .frame(width: 300, height: 156, alignment: .top)
        .clipped()
    }
  }

  /// Past every display, so nothing shows on screen.
  static func window(_ view: some View, appearance: NSAppearance.Name) -> NSWindow {
    let hosting = NSHostingView(rootView: view)
    let window = NSWindow(
      contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: hosting.fittingSize),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: appearance)
    window.contentView = hosting
    window.orderBack(nil)
    return window
  }

  static func capture(_ window: NSWindow) throws -> NSBitmapImageRep {
    let view = try #require(window.contentView)
    view.layoutSubtreeIfNeeded()
    let size = view.bounds.size
    let image = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    image.size = size
    view.cacheDisplay(in: view.bounds, to: image)
    return image
  }
}
