import OverlayCore

/// What the pill reports.
@MainActor struct PillActions {
  /// A hover here is VoiceOver opening or closing the list. The pointer goes through `PointerWatch`.
  var send: (PillEvent) -> Void = { _ in }
  var request: (CaptureRequest) -> Void = { _ in }
  #if FEATURE_LEARN_FROM_EDITS
    var offer = OfferActions()
  #endif
}
