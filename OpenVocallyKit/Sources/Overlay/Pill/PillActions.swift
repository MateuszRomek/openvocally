import OverlayCore

/// What the pill reports. The core decides what each one shows next.
@MainActor struct PillActions {
  var stop: () -> Void = {}
  /// The trash of a running video, which asks first.
  var trash: () -> Void = {}
  var keep: () -> Void = {}
  var discard: () -> Void = {}
  /// A row's trash, with the capture's file name.
  var remove: (String) -> Void = { _ in }
  /// VoiceOver opens and closes the list with it. The pointer goes through `PointerWatch`.
  var hover: (_ target: HoverTarget, _ isInside: Bool) -> Void = { _, _ in }
}
