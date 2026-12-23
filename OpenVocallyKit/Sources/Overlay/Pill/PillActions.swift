import OverlayCore

/// What the pill reports.
@MainActor struct PillActions {
  /// The core decides what each one shows next. The pointer goes through `PointerWatch`, so a hover
  /// here is VoiceOver opening or closing the list.
  var send: (PillEvent) -> Void = { _ in }
  var request: (CaptureRequest) -> Void = { _ in }
}
