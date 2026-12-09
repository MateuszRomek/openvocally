import AppKit
import Carbon.HIToolbox
import SwiftUI

enum Mode: String, CaseIterable { case screenshot, video }
enum Target: String, CaseIterable { case area, window, display }
enum Surface: String, CaseIterable { case solid = "Solid #161618", material = "Material (old)" }
enum Labels: String, CaseIterable { case iconWord = "Icon + word", iconOnly = "Icon only" }
enum StopPlacement: String, CaseIterable { case notch = "Notch wing", bar = "Bar at bottom centre" }
enum AfterCapture: String, CaseIterable { case close = "Close", stayOpen = "Stay open" }
enum HoverLook: String, CaseIterable { case edge = "White edge + hairline", tint = "Tinted fill" }
enum ShortcutHints: String, CaseIterable {
  case always = "Always", command = "While ⌘ is held", tooltips = "Tooltips only"
}
enum PrimaryLook: String, CaseIterable {
  case native = "Native prominent", plain = "⌘⇧5 plain text", custom = "Custom capsule (old)"
}

/// Copied from OpenVocallyKit's CaptureStyle so the lab has no dependency on the app.
struct Tokens {
  var dim: Double
  var edgeWidth: CGFloat
  var hairlineOpacity: Double
  var hairlineWidth: CGFloat
  var flashPeak: Double
  static let flashFade: TimeInterval = 0.14
  static let flashHoldReduced: TimeInterval = 0.1
  static let exitFade: TimeInterval = 0.12
  static let windowRadius: CGFloat = 10
  static let confirm: TimeInterval = 0.9

  static var current: Tokens {
    let ic = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    return Tokens(
      dim: ic ? 0.55 : 0.35, edgeWidth: ic ? 3 : 2, hairlineOpacity: ic ? 0.7 : 0.35,
      hairlineWidth: ic ? 1.5 : 1, flashPeak: ic ? 0.4 : 0.25)
  }
  static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

@Observable final class LabSettings {
  var surface = Surface.solid
  var labels = Labels.iconWord
  var stopPlacement = StopPlacement.notch
  var persist = true
  var afterCapture = AfterCapture.close
  var hoverLook = HoverLook.edge
  var primaryLook = PrimaryLook.plain
  var shortcutHints = ShortcutHints.command
  var commandHeld = false
  var reservesHints: Bool { shortcutHints != .tooltips }
  var showsHints: Bool { shortcutHints == .always || (shortcutHints == .command && commandHeld) }
  /// Called after a mode or target change from any source, so the highlight follows at once.
  @ObservationIgnored var onSelectionChange: (() -> Void)?
  var mode: Mode {
    didSet {
      if persist { UserDefaults.standard.set(mode.rawValue, forKey: "mode") }
      onSelectionChange?()
    }
  }
  var target: Target {
    didSet {
      if persist { UserDefaults.standard.set(target.rawValue, forKey: "target") }
      onSelectionChange?()
    }
  }
  var log: [String] = []

  init() {
    mode = Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .screenshot
    target = Target(rawValue: UserDefaults.standard.string(forKey: "target") ?? "") ?? .area
  }

  func note(_ line: String) {
    log.insert(line, at: 0)
    if log.count > 8 { log.removeLast() }
  }
}

struct ControlView: View {
  @Bindable var settings: LabSettings
  let simulate: () -> Void

  var body: some View {
    Form {
      Picker("Bar surface", selection: $settings.surface) {
        ForEach(Surface.allCases, id: \.self) { Text($0.rawValue) }
      }
      Picker("Labels", selection: $settings.labels) {
        ForEach(Labels.allCases, id: \.self) { Text($0.rawValue) }
      }
      Picker("Stop placement", selection: $settings.stopPlacement) {
        ForEach(StopPlacement.allCases, id: \.self) { Text($0.rawValue) }
      }
      Picker("After capture", selection: $settings.afterCapture) {
        ForEach(AfterCapture.allCases, id: \.self) { Text($0.rawValue) }
      }
      Picker("Window hover", selection: $settings.hoverLook) {
        ForEach(HoverLook.allCases, id: \.self) { Text($0.rawValue) }
      }
      Picker("Primary button", selection: $settings.primaryLook) {
        ForEach(PrimaryLook.allCases, id: \.self) { Text($0.rawValue) }
      }
      Picker("Shortcut hints", selection: $settings.shortcutHints) {
        ForEach(ShortcutHints.allCases, id: \.self) { Text($0.rawValue) }
      }
      Section {
        Text("Drag the bar by its background. Double-click the background to reset it to bottom centre.")
          .font(.caption).foregroundStyle(.secondary)
        Button("Simulate Capture key  ⌃⌥⌘C", action: simulate)
        Text("Switch to another app first, then press ⌃⌥⌘C so the bar opens over it.")
          .font(.caption).foregroundStyle(.secondary)
      }
      Section("Log") {
        ForEach(Array(settings.log.enumerated()), id: \.offset) { Text($0.element).font(.caption.monospaced()) }
      }
    }
    .formStyle(.grouped)
    .frame(width: 380, height: 560)
  }
}

final class HotKey {
  private var ref: EventHotKeyRef?
  nonisolated(unsafe) static var action: (() -> Void)?

  init(action: @escaping () -> Void) {
    Self.action = action
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, _, _ in
        DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.action?() } }
        return noErr
      }, 1, &spec, nil, nil)
    let id = EventHotKeyID(signature: OSType(0x4F56_4354), id: 1)
    RegisterEventHotKey(
      UInt32(kVK_ANSI_C), UInt32(controlKey | optionKey | cmdKey), id, GetApplicationEventTarget(), 0, &ref)
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  let settings = LabSettings()
  var window: NSWindow?
  var hotKey: HotKey?
  lazy var controller = CaptureController(settings: settings)

  func applicationDidFinishLaunching(_ notification: Notification) {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 380, height: 560), styleMask: [.titled, .closable, .miniaturizable],
      backing: .buffered, defer: false)
    window.title = "Capture toolbar lab"
    window.contentView = NSHostingView(
      rootView: ControlView(settings: settings) { [weak self] in self?.controller.captureKey() })
    window.center()
    window.makeKeyAndOrderFront(nil)
    self.window = window
    hotKey = HotKey { [weak self] in self?.controller.captureKey() }
    let args = CommandLine.arguments
    if args.contains(where: { $0.hasPrefix("--demo") }) {
      controller.demo = true
      settings.persist = false
      if args.contains("--demo-material") { settings.surface = .material }
      if args.contains("--demo-icons") { settings.labels = .iconOnly }
      if args.contains("--demo-stop-bar") { settings.stopPlacement = .bar }
      if args.contains("--demo-primary-native") { settings.primaryLook = .native }
      if args.contains("--demo-primary-custom") { settings.primaryLook = .custom }
      if args.contains("--demo-hints-always") { settings.shortcutHints = .always }
      if args.contains("--demo-hints-tooltips") { settings.shortcutHints = .tooltips }
      if let i = args.firstIndex(of: "--demo-offset"), i + 1 < args.count {
        let v = args[i + 1].split(separator: ",").compactMap { Double($0) }
        if v.count == 2 { controller.demoOffset = CGPoint(x: v[0], y: v[1]) }
      }
      controller.forceHover = args.contains("--demo-hover")
      if args.contains("--demo-bar") {
        settings.mode = args.contains("--demo-video") ? .video : .screenshot
        settings.target = .area
        controller.show()
        if args.contains("--demo-command-held") { settings.commandHeld = true }
      } else if args.contains("--demo-recording") {
        controller.startRecording(CGRect(x: 0, y: 0, width: 640, height: 400))
      }
      return
    }
    NSApp.activate()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main enum Main {
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
  }
}
