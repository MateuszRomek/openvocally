#if FEATURE_CAPTURE
  import AppKit
  import CoreGraphics
  import Foundation
  import Observation
  import Overlay
  import OverlayCore
  import os

  private let logger = Logger(subsystem: "com.openvocally.app", category: "app")

  /// The screen capture switch and the Screen Recording permission it depends on. The permission
  /// is asked for only when the user turns the switch on, so a user who never does sees no prompt.
  @MainActor @Observable final class ScreenCapture {
    static let enabledKey = "screenCaptureEnabled"

    private(set) var enabled = UserDefaults.standard.bool(forKey: ScreenCapture.enabledKey)
    private(set) var granted = CGPreflightScreenCaptureAccess() {
      didSet {
        guard granted != oldValue else { return }
        logger.notice("Screen Recording granted: \(self.granted, privacy: .public)")
      }
    }

    /// The capture bar's last mode and target and its place per display.
    static let barMemory = CaptureBarMemory(.standard)

    static var barPositions: CaptureBarPositions {
      CaptureBarPositions(offset: { barMemory.offset(on: $0) }, save: { barMemory.save($0, on: $1) })
    }

    /// A missing permission counts only while the switch is on.
    var needsPermission: Bool { enabled && !granted }

    /// Arms or disarms the Capture key.
    @ObservationIgnored var onEnabledChange: (Bool) -> Void = { _ in }

    func setEnabled(_ on: Bool) {
      enabled = on
      onEnabledChange(on)
      UserDefaults.standard.set(on, forKey: Self.enabledKey)
      guard on else { return }
      granted = CGPreflightScreenCaptureAccess()
      if !granted { requestAccess() }
    }

    /// macOS shows its own alert the first time and returns false without one after that, so
    /// the block keeps a button to System Settings for a denied permission.
    private func requestAccess() {
      granted = CGRequestScreenCaptureAccess()
    }

    /// The permission changes in System Settings, so it is read again whenever the app comes
    /// back to the front. That also catches a permission revoked while the switch is on.
    func refreshGrant() {
      granted = CGPreflightScreenCaptureAccess()
    }
  }
#endif
