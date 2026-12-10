import AppKit
import SwiftUI

/// `swift run CapturePolishLab [--scene NAME] [--snapshot PATH]`
/// Bar scenes: bar-<A|C|D>[-dark|-light|-color][-hover|-hints], e.g. bar-C-light, bar-A-hover.
/// Pill scenes: pill-1, pill-3-video, pill-recording, hover-3, hover-trash,
/// hover-2, hover-7, all (every variant and a live pill). With no scene it opens the interactive lab.
struct Root: View {
  let scene: String
  @State var captures: [Capture]
  @State var removed = false

  init(scene: String) {
    self.scene = scene
    let n =
      switch scene {
      case "pill-1": 1
      case "hover-7": 7
      case "pill-recording": 2
      default: 3
      }
    _captures = State(initialValue: Fake.captures(n, latestVideo: scene == "pill-3-video"))
  }

  var body: some View {
    Group {
      switch scene {
      case let bar where bar.hasPrefix("bar-"): BarScene(spec: bar)
      case "pill-1", "pill-3-video": NotchScene(captures: $captures)
      case "pill-recording": NotchScene(captures: $captures, recording: true)
      case "hover-3", "hover-7": NotchScene(captures: $captures, forceHover: true)
      case "hover-trash": NotchScene(captures: $captures, forceHover: true, trashHover: 2)
      case "hover-2":
        NotchScene(captures: $captures, forceHover: true)
          .task {
            try? await Task.sleep(for: .milliseconds(400))
            withAnimation(P.collapse) { _ = captures.remove(at: 1) }
          }
      case "lab": LabScene()
      default:
        HStack(alignment: .top, spacing: 0) {
          VStack(spacing: 0) {
            ForEach([Backdrop.dark, .light, .color], id: \.self) { backdrop in
              HStack(spacing: 0) {
                ForEach(GroupVariant.allCases) { CaptureBarLab(variant: $0, hints: false) }
              }
              .background(backdrop.view)
            }
          }
          VStack {
            NotchScene(captures: $captures)
            Button("Reset 7 captures") { captures = Fake.captures(7, latestVideo: true) }.padding(8)
          }
        }
      }
    }
    .background(Color(white: 0.2))
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
  var window: NSWindow?

  func applicationDidFinishLaunching(_ notification: Notification) {
    let args = CommandLine.arguments
    func value(_ flag: String) -> String? {
      args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    }
    let scene = value("--scene") ?? "lab"
    let window = NSWindow(
      contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = "Capture polish lab: \(scene)"
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = NSHostingView(rootView: Root(scene: scene))
    window.setContentSize(window.contentView!.fittingSize)
    window.center()
    self.window = window
    if args.contains("--inactive") {
      window.orderFrontRegardless()
    } else {
      window.makeKeyAndOrderFront(nil)
      NSApp.activate()
    }
    if let path = value("--snapshot") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        let task = Process()
        task.executableURL = URL(filePath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", path]
        try? task.run()
        task.waitUntilExit()
        NSApp.terminate(nil)
      }
    } else {
      FileHandle.standardError.write(Data("CapturePolishLab running (\(scene)). Close the window or press Ctrl-C to quit.\n".utf8))
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// The owner's lab: one bar over a backdrop, with the variant, backdrop, simulated
/// accessibility settings and F's opacities live.
struct LabScene: View {
  @State var variant = GroupVariant.f
  @State var backdrop = Backdrop.light
  @State var tune = Tune()
  @State var hints = false

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      CaptureBarLab(variant: variant, hints: hints, tune: tune)
        .id(variant)
        .frame(width: 720, height: 380)
        .background(backdrop.view)
      Form {
        Picker("Variant", selection: $variant) {
          Text("A solid").tag(GroupVariant.a)
          Text("C clear glass").tag(GroupVariant.c)
          Text("F tinted glass + dividers").tag(GroupVariant.f)
        }
        Picker("Backdrop", selection: $backdrop) {
          Text("Dark desktop").tag(Backdrop.dark)
          Text("Light web page").tag(Backdrop.light)
          Text("Colourful wallpaper").tag(Backdrop.color)
        }
        Toggle("Increase Contrast", isOn: $tune.increaseContrast)
        Toggle("Reduce Transparency", isOn: $tune.reduceTransparency)
        Toggle("Key hints", isOn: $hints)
        LabeledContent("Divider \(Int((tune.divider * 100).rounded())) %") {
          Slider(value: $tune.divider, in: 0.10...0.50)
        }
        LabeledContent("Unselected \(Int((tune.unselected * 100).rounded())) %") {
          Slider(value: $tune.unselected, in: 0.40...0.90)
        }
        Text("Click the bar, then S V A W D. Opacities and IC apply to F.")
          .font(.caption).foregroundStyle(.secondary)
      }
      .formStyle(.grouped)
      .frame(width: 340, height: 380)
    }
  }
}

/// One bar over one backdrop, parsed from `bar-<variant>[-backdrop][-hover|-hints|-ic|-rt]`.
struct BarScene: View {
  let spec: String
  var body: some View {
    let parts = spec.split(separator: "-").map(String.init)
    let variant = GroupVariant(rawValue: parts.count > 1 ? parts[1] : "C") ?? .c
    let backdrop = parts.compactMap(Backdrop.init(rawValue:)).first ?? .dark
    CaptureBarLab(
      variant: variant, hints: parts.contains("hints"),
      hovered: parts.contains("hover") ? "Video" : nil,
      tune: Tune(increaseContrast: parts.contains("ic"), reduceTransparency: parts.contains("rt"))
    )
    .background(backdrop.view)
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
