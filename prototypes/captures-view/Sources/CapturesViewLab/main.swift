import AppKit
import SwiftUI

/// `swift run CapturesViewLab [--variant A|B] [--state one|three|nine|video|missing]
/// [--light] [--hover N] [--focus N] [--quicklook N] [--snapshot PATH] [--contrast]`
struct Options {
  var snapshot: String?

  static func apply(_ args: [String], to model: LabModel) -> Options {
    var options = Options()
    var i = 1
    func value() -> String? {
      i += 1
      return i < args.count ? args[i] : nil
    }
    while i < args.count {
      switch args[i] {
      case "--variant": model.variant = value().flatMap(Variant.init(rawValue:)) ?? model.variant
      case "--state": model.state = value().flatMap(DemoState.init(rawValue:)) ?? model.state
      case "--hover": model.hover = value().flatMap(Int.init)
      case "--focus": model.focus = value().flatMap(Int.init)
      case "--quicklook": model.quickLook = value().flatMap(Int.init)
      case "--snapshot": options.snapshot = value()
      case "--light": model.dark = false
      case "--contrast": model.contrast = true
      default: break
      }
      i += 1
    }
    return options
  }
}

struct ControlView: View {
  @Bindable var model: LabModel

  var body: some View {
    Form {
      Picker("Variant", selection: $model.variant) {
        ForEach(Variant.allCases) { Text($0.label).tag($0) }
      }
      Picker("State", selection: $model.state) {
        ForEach(DemoState.allCases) { Text($0.label).tag($0) }
      }
      Toggle("Dark", isOn: $model.dark)
      Toggle("Increase Contrast", isOn: $model.contrast)
      Text("Tab to a tile, Space for Quick Look, Esc to close it. Click opens; drag a tile out to Finder.")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .formStyle(.grouped)
    .frame(width: 320, height: 260)
    .onChange(of: model.state) { model.quickLook = nil }
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  let model = LabModel()
  var windows: [NSWindow] = []

  func applicationDidFinishLaunching(_ notification: Notification) {
    let options = Options.apply(CommandLine.arguments, to: model)
    let preview = window(
      "Captures lab", DetailPreview().environment(model), at: NSPoint(x: 420, y: 200))
    model.window = preview
    preview.appearance = NSAppearance(named: model.dark ? .darkAqua : .aqua)
    // Opening the window must not put a focus ring on the first tile; Tab moves focus in.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { preview.makeFirstResponder(nil) }
    if let path = options.snapshot {
      NSApp.activate()
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        let task = Process()
        task.executableURL = URL(filePath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-o", "-l", "\(preview.windowNumber)", path]
        try? task.run()
        task.waitUntilExit()
        NSApp.terminate(nil)
      }
    } else {
      FileHandle.standardError.write(Data("CapturesViewLab running. Close the windows or press Ctrl-C to quit.\n".utf8))
      _ = window("Controls", ControlView(model: model), at: NSPoint(x: 60, y: 400))
      NSApp.activate()
    }
  }

  func applicationWillTerminate(_ notification: Notification) {
    FileHandle.standardError.write(Data("CapturesViewLab quit.\n".utf8))
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  private func window(_ title: String, _ view: some View, at origin: NSPoint) -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 360, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = title
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: view)
    window.setContentSize(window.contentView!.fittingSize)
    window.setFrameOrigin(origin)
    window.makeKeyAndOrderFront(nil)
    windows.append(window)
    return window
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
