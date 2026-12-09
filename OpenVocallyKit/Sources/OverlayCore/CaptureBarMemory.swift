#if FEATURE_CAPTURE
  import CoreGraphics
  import DictationCore
  import Foundation

  /// The capture bar's settings across launches: the last mode and target, and where the user
  /// left the bar on each display, as an offset from that display's visible frame.
  public struct CaptureBarMemory {
    private let defaults: UserDefaults
    static let modeKey = "captureBarMode"
    static let targetKey = "captureBarTarget"
    static let positionsKey = "captureBarPositions"

    public init(_ defaults: UserDefaults) {
      self.defaults = defaults
    }

    public var mode: CaptureMode {
      defaults.string(forKey: Self.modeKey).flatMap(CaptureMode.init(rawValue:)) ?? .screenshot
    }

    public var target: CaptureTarget {
      defaults.string(forKey: Self.targetKey).flatMap(CaptureTarget.init(rawValue:)) ?? .area
    }

    public func save(mode: CaptureMode, target: CaptureTarget) {
      defaults.set(mode.rawValue, forKey: Self.modeKey)
      defaults.set(target.rawValue, forKey: Self.targetKey)
    }

    public func offset(on display: CGDirectDisplayID) -> CGPoint? {
      guard let pair = positions[String(display)], pair.count == 2 else { return nil }
      return CGPoint(x: pair[0], y: pair[1])
    }

    /// nil forgets the display's place, so the bar opens at bottom centre there again.
    public func save(_ offset: CGPoint?, on display: CGDirectDisplayID) {
      var all = positions
      all[String(display)] = offset.map { [$0.x, $0.y] }
      defaults.set(all, forKey: Self.positionsKey)
    }

    private var positions: [String: [Double]] {
      defaults.dictionary(forKey: Self.positionsKey) as? [String: [Double]] ?? [:]
    }
  }
#endif
