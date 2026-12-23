/// The one element of a group that the pointer is on.
///
/// Each element keeping its own flag would leave two lit: SwiftUI keeps the last one hovered when a
/// window that let the pointer go reports its return without an exit.
public struct SoleHover<ID: Equatable & Sendable>: Equatable, Sendable {
  public private(set) var current: ID?

  public init() {}

  /// What `onHover` of the element `id` says. While `isHeld` nothing changes.
  public mutating func report(_ id: ID, isOn: Bool, isHeld: Bool = false) {
    guard !isHeld else { return }
    if isOn { current = id } else if current == id { current = nil }
  }
}
