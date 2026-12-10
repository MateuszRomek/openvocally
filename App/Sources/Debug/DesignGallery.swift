#if DEBUG
  import AppKit
  import DesignSystem
  import DictationCore
  import Overlay
  #if FEATURE_CAPTURE
    import Paste
  #endif
  import SwiftUI

  /// Debug-only page that renders every design token under each appearance the app supports.
  /// Launch with `-designGallery YES` to open it at start, and add
  /// `-designGallerySection <name>` to show one section.
  struct DesignGallery: View {
    private static let appearances: [(title: String, name: NSAppearance.Name)] = [
      ("Light", .aqua),
      ("Dark", .darkAqua),
      ("Increase Contrast, light", .accessibilityHighContrastAqua),
      ("Increase Contrast, dark", .accessibilityHighContrastDarkAqua),
    ]

    private let sections: [GallerySection] = {
      let only = UserDefaults.standard.string(forKey: "designGallerySection")
      return GallerySection.allCases.filter { only == nil || $0.rawValue == only }
    }()

    @State private var natural = CGSize.zero

    var body: some View {
      GeometryReader { viewport in
        ScrollView([.horizontal, .vertical]) {
          if sections.allSatisfy({ $0 == .notch || $0 == .notchReduceMotion }) {
            let scale =
              natural.width > 0
              ? min(1, viewport.size.width / natural.width, viewport.size.height / natural.height) : 1
            content
              .fixedSize()
              .onGeometryChange(for: CGSize.self) {
                $0.size
              } action: {
                natural = $0
              }
              .scaleEffect(scale, anchor: .topLeading)
              .frame(width: natural.width * scale, height: natural.height * scale, alignment: .topLeading)
          } else {
            content
          }
        }
      }
    }

    private var content: some View {
      VStack(alignment: .leading, spacing: Space.xxl.points) {
        SystemSettingsNote()
        let columns = sections.filter { ![.motion, .notch, .notchReduceMotion].contains($0) }
        if !columns.isEmpty {
          HStack(alignment: .top, spacing: 0) {
            ForEach(Self.appearances, id: \.title) { appearance in
              AppearanceHost(appearance: appearance.name) {
                TokenColumn(
                  title: appearance.title, sections: columns,
                  increasedContrast: [.accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
                    .contains(appearance.name))
              }
            }
          }
        }
        ForEach([false, true], id: \.self) { reduceMotion in
          if sections.contains(reduceMotion ? .notchReduceMotion : .notch) {
            HStack(alignment: .top, spacing: 0) {
              ForEach(Self.appearances, id: \.title) { appearance in
                AppearanceHost(appearance: appearance.name) {
                  NotchColumn(title: appearance.title, reduceMotion: reduceMotion)
                }
              }
            }
          }
        }
        if sections.contains(.motion) {
          MotionSection()
        }
      }
      .padding(Space.xl)
    }
  }

  private enum GallerySection: String, CaseIterable {
    case type
    case spacing
    case radius
    case color
    case surface
    case notch
    case notchReduceMotion = "notch-reduce-motion"
    case components
    case sidebar
    case panels
    case motion
    case language
    #if FEATURE_CAPTURE
      case capturePill = "capture-pill"
      case captureScrim = "capture-scrim"
      case captureStrip = "capture-strip"
      case captureBar = "capture-bar"
      case captureStopWing = "capture-stop-wing"
    #endif
  }

  /// Hosts content in its own NSHostingView so system colors, materials and glass resolve
  /// against a forced appearance, the same way they do in a window.
  private struct AppearanceHost<Content: View>: NSViewRepresentable {
    let appearance: NSAppearance.Name
    let content: Content

    init(appearance: NSAppearance.Name, @ViewBuilder content: () -> Content) {
      self.appearance = appearance
      self.content = content()
    }

    func makeNSView(context: Context) -> NSHostingView<Content> {
      let view = NSHostingView(rootView: content)
      view.appearance = NSAppearance(named: appearance)
      return view
    }

    func updateNSView(_ view: NSHostingView<Content>, context: Context) {
      view.rootView = content
    }

    func sizeThatFits(
      _ proposal: ProposedViewSize, nsView: NSHostingView<Content>, context: Context
    ) -> CGSize? {
      nsView.fittingSize
    }
  }

  private struct SystemSettingsNote: View {
    var body: some View {
      let workspace = NSWorkspace.shared
      VStack(alignment: .leading, spacing: Space.xs.points) {
        Text("Design Gallery").textStyle(.largeTitle)
        Text(
          "System settings now: Reduce Transparency \(state(workspace.accessibilityDisplayShouldReduceTransparency)), Increase Contrast \(state(workspace.accessibilityDisplayShouldIncreaseContrast)), Reduce Motion \(state(workspace.accessibilityDisplayShouldReduceMotion))."
        )
        .textStyle(.callout)
        Text(
          "Materials and Liquid Glass read Reduce Transparency from the system, so no column can force it. Turn it on in System Settings › Accessibility › Display and reopen this window to check the fallback."
        )
        .textStyle(.callout)
        .foregroundStyle(.secondary)
      }
    }

    private func state(_ on: Bool) -> String { on ? "on" : "off" }
  }

  private struct TokenColumn: View {
    let title: String
    let sections: [GallerySection]
    let increasedContrast: Bool

    var body: some View {
      VStack(alignment: .leading, spacing: Space.xxl.points) {
        Text(title).textStyle(.title3).fontWeight(.semibold)
        ForEach(sections, id: \.self) { section in
          switch section {
          case .type: TypeSection()
          case .spacing: SpacingSection()
          case .radius:
            RadiusSection()
            IconSizeSection()
          case .color: ColorSection()
          case .surface: SurfaceSection()
          case .components: ComponentsSection()
          case .sidebar: SidebarSection()
          case .panels: PanelsSection()
          case .motion, .notch, .notchReduceMotion: EmptyView()
          case .language: LanguageSection()
          #if FEATURE_CAPTURE
            case .capturePill: CapturePillSection()
            case .captureScrim: CaptureScrimSection(increasedContrast: increasedContrast)
            case .captureStrip: CaptureStripSection(increasedContrast: increasedContrast)
            case .captureBar: CaptureBarSection(increasedContrast: increasedContrast)
            case .captureStopWing: CaptureStopWingSection()
          #endif
          }
        }
      }
      .padding(Space.xl)
      .frame(width: 340, alignment: .topLeading)
      .background(.token(.windowBackground))
      .tint(.token(.accent))
    }
  }

  private struct SectionTitle: View {
    let text: String

    var body: some View {
      Text(text).textStyle(.headline).foregroundStyle(.secondary)
    }
  }

  private struct TypeSection: View {
    var body: some View {
      VStack(alignment: .leading, spacing: Space.m.points) {
        SectionTitle(text: "Type")
        ForEach(TextStyle.allCases, id: \.self) { style in
          VStack(alignment: .leading, spacing: Space.xxs.points) {
            Text(sample(for: style)).textStyle(style).lineLimit(1)
            Text("\(style.rawValue) · \(Int(style.points)) pt")
              .textStyle(.caption)
              .foregroundStyle(.tertiary)
          }
        }
      }
    }

    private func sample(for style: TextStyle) -> String {
      switch style {
      case .numeral: "1,284"
      case .code: "~/Library/Application Support"
      case .overlayLabel: "Transcribing"
      case .overlayGlyph: "Paste ⌘V"
      case .captureBadge: "▶ 0:42"
      default: "Hold the shortcut and speak."
      }
    }
  }

  private struct SpacingSection: View {
    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        SectionTitle(text: "Spacing")
        ForEach(Space.allCases, id: \.self) { space in
          HStack(spacing: Space.m.points) {
            Rectangle()
              .fill(.token(.accent))
              .frame(width: space.points, height: Space.m.points)
              .frame(width: Space.xxxl.points, alignment: .leading)
            Text("\(String(describing: space)) · \(Int(space.points)) pt").textStyle(.callout)
          }
        }
      }
    }
  }

  private struct RadiusSection: View {
    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        SectionTitle(text: "Corner radius")
        HStack(spacing: Space.l.points) {
          ForEach(Radius.allCases, id: \.self) { radius in
            VStack(spacing: Space.xs.points) {
              radius.shape
                .fill(.token(.contentBackground))
                .overlay(radius.shape.stroke(.token(.separator)))
                .frame(width: 72, height: 48)
              Text("\(String(describing: radius)) · \(Int(radius.points))").textStyle(.caption)
            }
          }
        }
      }
    }
  }

  private struct IconSizeSection: View {
    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        SectionTitle(text: "Icon size")
        HStack(spacing: Space.l.points) {
          ForEach(IconSize.allCases, id: \.self) { size in
            VStack(spacing: Space.xs.points) {
              AppIcon(bundleID: nil, size: size)
              Text("\(String(describing: size)) · \(Int(size.points))").textStyle(.caption)
            }
          }
        }
      }
    }
  }

  private struct ColorSection: View {
    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        SectionTitle(text: "Color")
        ForEach(SemanticColor.allCases, id: \.self) { color in
          HStack(spacing: Space.s.points) {
            Circle()
              .fill(color.color)
              .overlay(Circle().stroke(.token(.separator)))
              .frame(width: Space.l.points, height: Space.l.points)
            Text(color.rawValue).textStyle(.callout)
          }
        }
        HStack(spacing: Space.m.points) {
          Button("Continue") {}.appButton(.primary)
          Button("Cancel") {}.appButton()
          Toggle("Sounds", isOn: .constant(true)).switchStyle().fixedSize()
        }
        .tint(.token(.accent))
        Text("Paste ⌘V")
          .textStyle(.overlayLabel)
          .foregroundStyle(.token(.onAccent))
          .padding(.horizontal, Space.m)
          .padding(.vertical, Space.s)
          .background(.token(.accent), in: Capsule())
        HStack(spacing: Space.m.points) {
          Text("primary").foregroundStyle(.primary)
          Text("secondary").foregroundStyle(.secondary)
          Text("tertiary").foregroundStyle(.tertiary)
        }
        .textStyle(.callout)
      }
    }
  }

  private struct SurfaceSection: View {
    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        SectionTitle(text: "Surface")
        sample
        sample
          .padding(Space.m)
          .background(
            LinearGradient(
              colors: [.token(.accent), .token(.success), .token(.attention)],
              startPoint: .leading, endPoint: .trailing),
            in: Radius.card.shape)
      }
    }

    private var sample: some View {
      HStack(spacing: Space.m.points) {
        VStack(alignment: .leading, spacing: Space.xxs.points) {
          Text("1,284").textStyle(.numeral)
          Text("words today").textStyle(.callout).foregroundStyle(.secondary)
        }
        .padding(Space.l)
        .surface(.card, in: Radius.card.shape)
        VStack(alignment: .leading, spacing: Space.s.points) {
          Label("Control", systemImage: "slider.horizontal.3")
            .textStyle(.overlayLabel)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .surface(.control, in: Capsule())
          Label("Dark control", systemImage: "camera")
            .textStyle(.overlayLabel)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .surface(.darkControl, in: Capsule())
            .environment(\.colorScheme, .dark)
          Label("Recording", systemImage: "mic.fill")
            .textStyle(.overlayLabel)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .surface(.notch, in: Capsule())
        }
      }
    }
  }

  private struct SidebarSection: View {
    var body: some View {
      VStack(alignment: .leading, spacing: Space.l.points) {
        SectionTitle(text: "Sidebar")
        SectionHeader(title: "Sidebar footer", detail: "Selected, plain, with an accessory")
        SidebarFooter {
          SidebarRow("Settings", systemImage: "gearshape", isSelected: true, action: {})
          SidebarRow("Help", systemImage: "questionmark.circle", isSelected: false, action: {})
          SidebarRow("Settings", systemImage: "gearshape", isSelected: false, action: {}) {
            StatusIcon(.attention)
          }
        }
        SectionHeader(
          title: "Sidebar notice", detail: "Update ready, update available, at the sidebar's width")
        SidebarFooter {
          SidebarNotice(
            "Restart to Update", detail: "Version 1.4.0", systemImage: "arrow.clockwise.circle.fill",
            action: {})
          SidebarNotice(
            "Update Available", detail: "Version 1.10.12", systemImage: "arrow.down.circle.fill", action: {})
        } content: {
          SidebarRow("Settings", systemImage: "gearshape", isSelected: false, action: {})
        }
        // The main window's sidebar column width, so a notice that overflows it truncates here too.
        .frame(width: 200)
      }
    }
  }

  private struct LanguageSection: View {
    private let languages = ["en_US", "en_GB", "pl_PL", "de_DE", "es_ES", "fr_FR", "ja_JP"]
      .map(Locale.init(identifier:))

    var body: some View {
      VStack(alignment: .leading, spacing: Space.l.points) {
        SectionTitle(text: "Language picker")
        SectionHeader(title: "Control", detail: "Chosen, then none chosen")
        LanguagePicker(languages: languages, chosen: languages[2]) { _ in }
        LanguagePicker(languages: languages, chosen: nil) { _ in }
        SectionHeader(title: "Popover content")
        LanguagePopover(languages: languages, chosen: languages[2]) { _ in }
          .frame(width: 300, height: 360)
          .background(.token(.selection), in: Radius.panel.shape)
      }
    }
  }

  #if FEATURE_CAPTURE
    private struct CapturePillSection: View {
      /// A stand-in screenshot for the thumbnail: a window on a desktop.
      private static let sampleShot = NSImage(size: CGSize(width: 64, height: 40), flipped: false) { rect in
        NSColor.systemTeal.setFill()
        rect.fill()
        NSColor.windowBackgroundColor.setFill()
        NSBezierPath(roundedRect: rect.insetBy(dx: 10, dy: 8), xRadius: 4, yRadius: 4).fill()
        return true
      }

      private static func items(_ count: Int, latestVideo: Bool = false) -> [CapturePill.Item] {
        let sources = ["Safari", "Xcode", "Figma", "Mail", "Notes", "Terminal"]
        return (0..<count).map { index in
          let video = latestVideo && index == count - 1
          return CapturePill.Item(
            id: "\(index)", thumbnail: sampleShot, video: video ? .seconds(42) : nil,
            source: sources[index % sources.count])
        }
      }

      var body: some View {
        VStack(alignment: .leading, spacing: Space.l.points) {
          SectionTitle(text: "Capture pill")
          SectionHeader(title: "No captures", detail: "The pill is hidden")
          SectionHeader(
            title: "Closed", detail: "Latest capture and the count of all; a video's poster carries ▶")
          HStack(alignment: .top, spacing: Space.m.points) {
            CapturePill(Self.items(1))
            CapturePill(Self.items(3, latestVideo: true))
            CapturePill([CapturePill.Item(id: "x", thumbnail: nil)])
          }
          SectionHeader(title: "Hovered", detail: "The list: 40 pt rows, trash per row")
          CapturePill(Self.items(3, latestVideo: true), forcesOpen: true)
          SectionHeader(title: "Trash hovered", detail: "Ghost trash turns red")
          CapturePill(Self.items(2), forcesOpen: true, forcesTrash: "1")
          SectionHeader(title: "Seven captures", detail: "Five rows, then it scrolls")
          CapturePill(Self.items(7, latestVideo: true), forcesOpen: true)
        }
      }
    }
  #endif

  #if FEATURE_CAPTURE
    private struct CaptureStripSection: View {
      let increasedContrast: Bool

      private struct Sample {
        let width: CGFloat
        let height: CGFloat
        let color: NSColor
        let source: String?
        var video: String?
        var missing = false
      }

      private static let samples: [Sample] = [
        Sample(width: 1600, height: 1000, color: .systemTeal, source: "Xcode"),
        Sample(width: 1200, height: 900, color: .systemOrange, source: "Safari"),
        Sample(width: 1920, height: 1080, color: .systemPurple, source: nil, video: "0:42"),
        Sample(width: 600, height: 1000, color: .systemGreen, source: "Messages"),
        Sample(width: 2400, height: 800, color: .systemBlue, source: "Studio Display"),
        Sample(width: 1000, height: 1000, color: .systemPink, source: "Figma"),
        Sample(width: 1440, height: 900, color: .systemIndigo, source: nil),
        Sample(width: 1280, height: 800, color: .systemBrown, source: "Terminal"),
        Sample(width: 1600, height: 1000, color: .systemRed, source: "Notes"),
      ]

      /// A stand-in capture: a window on a desktop.
      nonisolated static func sample(
        width: CGFloat = 160, height: CGFloat = 100, color: NSColor = .systemTeal
      )
        -> NSImage
      {
        NSImage(size: CGSize(width: width, height: height), flipped: false) { rect in
          color.setFill()
          rect.fill()
          NSColor.windowBackgroundColor.setFill()
          NSBezierPath(
            roundedRect: rect.insetBy(dx: rect.width / 8, dy: rect.height / 6), xRadius: 6, yRadius: 6
          ).fill()
          return true
        }
      }

      private func row(
        _ samples: [Sample], hovered: Int? = nil, focused: Int? = nil
      ) -> some View {
        CaptureRow(count: samples.count) {
          ForEach(Array(samples.enumerated()), id: \.offset) { index, sample in
            CaptureTile(
              image: sample.missing
                ? nil : Self.sample(width: sample.width, height: sample.height, color: sample.color),
              kind: sample.video.map { .video(duration: $0) } ?? .screenshot, number: index + 1,
              source: sample.source, missing: sample.missing, hovered: index == hovered,
              focusRing: index == focused, increasedContrast: increasedContrast)
          }
        }
        .frame(width: 320, alignment: .leading)  // allowed: fits a gallery column, like a narrow detail pane
        .clipped()
      }

      var body: some View {
        VStack(alignment: .leading, spacing: Space.l.points) {
          SectionTitle(text: "Captures row")
          SectionHeader(title: "One", detail: "A single screenshot")
          row(Array(Self.samples.prefix(1)))
          SectionHeader(title: "Three", detail: "Screenshots and a video, in capture order")
          row(Array(Self.samples.prefix(3)))
          SectionHeader(title: "Nine", detail: "Overflow fades at the trailing edge")
          row(Self.samples)
          SectionHeader(title: "Video", detail: "Length badge; no source reads Recording")
          row([Self.samples[2]])
          SectionHeader(title: "Missing", detail: "A deleted file between two screenshots")
          row([
            Self.samples[0], Sample(width: 1, height: 1, color: .clear, source: "Safari", missing: true),
            Self.samples[1],
          ])
          SectionHeader(title: "Hover and focus", detail: "Tile 1 hovered, tile 2 focused")
          row(Array(Self.samples.prefix(3)), hovered: 0, focused: 1)
        }
      }
    }
  #endif

  private struct ComponentsSection: View {
    var body: some View {
      VStack(alignment: .leading, spacing: Space.l.points) {
        SectionTitle(text: "Components")
        SectionHeader(title: "Buttons", detail: "ButtonVariant × ControlScale")
        ForEach(ControlScale.allCases, id: \.self) { size in
          HStack(spacing: Space.s.points) {
            ForEach(ButtonVariant.allCases, id: \.self) { variant in
              Button(variant.rawValue.capitalized) {}.appButton(variant, size: size)
            }
          }
        }
        SectionHeader(title: "Status")
        VStack(alignment: .leading, spacing: Space.m.points) {
          ForEach(Status.allCases, id: \.self) { status in
            StatusRow(title: status.rawValue.capitalized, detail: detail(for: status), status: status)
          }
        }
        SectionHeader(title: "Tags")
        HStack(spacing: Space.xs.points) {
          Tag("Active", systemImage: "checkmark.circle.fill", tint: .success)
          Tag("Loading", systemImage: "arrow.down.circle")
          Tag("25 languages")
          Tag("483 MB")
        }
        SectionHeader(title: "Copy button", detail: "Press it: the confirmation holds 1.2 s")
        HStack(spacing: Space.l.points) {
          GalleryCopyButton(showsTitle: false)
          GalleryCopyButton(showsTitle: true)
        }
        SectionHeader(title: "Icon buttons", detail: "Quiet actions beside a copy button")
        HStack(spacing: Space.xs.points) {
          GalleryCopyButton(showsTitle: false)
          IconButton("Delete", systemImage: "trash") {}
          IconButton("Close", systemImage: "xmark") {}
        }
        SectionHeader(title: "Key caps")
        HStack(spacing: Space.xs.points) {
          KeyCap("fn")
          KeyCap("⌘V")
          KeyCap("⌥ Space")
          KeyCap("Right ⌘", isPressed: true)
          KeyCap("")
        }
        SectionHeader(title: "Large key caps", detail: "One key per cap; pressed, it sinks onto its side")
        HStack(spacing: Space.s.points) {
          KeyCap("⌥", size: .large)
          KeyCap("Space", size: .large)
          KeyCap("D", size: .large)
          KeyCap("fn", isPressed: true, size: .large)
        }
        SectionHeader(
          title: "Confetti", detail: "Fires on a trigger change; festive colors, nothing under Reduce Motion")
        GalleryConfetti()
        SectionHeader(title: "Countdown bar", detail: "Restarts a 10 s window each time the gallery opens")
        CountdownBar(until: .now.addingTimeInterval(10), total: .seconds(10))
          .frame(width: 190)
        #if FEATURE_CAPTURE
          SectionHeader(title: "Capture scrim", detail: "Every state is in the capture-scrim section")
        #endif
      }
    }

    private func detail(for status: Status) -> String {
      switch status {
      case .ok: "Granted"
      case .progress: "Loading"
      case .attention: "Allow OpenVocally in System Settings"
      case .failed: "Couldn't load. Restart to try again."
      }
    }
  }

  #if FEATURE_CAPTURE
    /// The capture bar in Screenshot and Video, with the ⌘-held keycap badges, on the column's
    /// window and on a light page, where its glass is hardest to read.
    private struct CaptureBarSection: View {
      let increasedContrast: Bool

      var body: some View {
        VStack(alignment: .leading, spacing: Space.s.points) {
          SectionTitle(text: "Capture bar")
          SectionHeader(title: "Screenshot, Area", detail: "Armed with the last mode and target")
          bar(video: false, target: .area)
          SectionHeader(title: "Light page", detail: "Window hovered; worst case for the glass")
          bar(video: false, target: .area, hovered: .window).background(LightPage()).clipped()
          SectionHeader(title: "Video, Window", detail: "Record in red, in Capture's slot")
          bar(video: true, target: .window).background(LightPage()).clipped()
          SectionHeader(title: "⌘ held", detail: "Keycap badges in the reserved strip; the bar does not move")
          bar(video: false, target: .display, hints: true)
          SectionHeader(title: "Reduce Motion", detail: "No press scale; the selection fades")
          bar(video: false, target: .area, reduceMotion: true)
        }
      }

      private func bar(
        video: Bool, target: CaptureBarItem, hints: Bool = false, hovered: CaptureBarItem? = nil,
        reduceMotion: Bool = false
      ) -> some View {
        CaptureBar(
          video: video, target: target, showsHints: hints, increasedContrast: increasedContrast,
          reduceMotion: reduceMotion, hovered: hovered
        )
        .fixedSize()
        .scaleEffect(0.42, anchor: .topLeading)  // allowed: a 0.5 sample clipped the narrowest column
        .frame(width: 290, height: 52, alignment: .topLeading)
      }
    }

    /// A white page with blue and grey text lines, as under a bar over a browser.
    private struct LightPage: View {
      var body: some View {
        VStack(alignment: .leading, spacing: Space.xs.points) {
          ForEach(0..<6, id: \.self) { line in
            Capsule().fill(Color(nsColor: line == 0 ? .systemBlue : .darkGray))
              .frame(width: CGFloat(120 + line * 23 % 140), height: Space.xs.points)
          }
        }
        .padding(Space.s.points)
        .frame(width: 400, height: 60, alignment: .topLeading)
        .background(Color(nsColor: .white))
      }
    }

    /// The Stop wing of a recording video: at rest, hovered and confirming a discard.
    private struct CaptureStopWingSection: View {
      var body: some View {
        VStack(alignment: .leading, spacing: Space.s.points) {
          SectionTitle(text: "Capture Stop wing")
          SectionHeader(title: "Rest", detail: "Red square and the timer")
          CaptureStopWing(since: .now, elapsed: .seconds(83), keyLabel: "⌥S")
          SectionHeader(title: "Hover", detail: "Stop recording, the Capture key and the trash")
          CaptureStopWing(since: .now, elapsed: .seconds(83), keyLabel: "⌥S", forcesHover: true)
            .fixedSize()
          SectionHeader(title: "Hover, Reduce Motion", detail: "Widens without the spring")
          CaptureStopWing(
            since: .now, elapsed: .seconds(83), keyLabel: "⌥S", forcesHover: true, reduceMotion: true
          )
          .fixedSize()
          SectionHeader(title: "Discard", detail: "The trash asks first")
          CaptureStopWing(since: .now, elapsed: .seconds(83), keyLabel: "⌥S", forcesConfirm: true)
            .fixedSize()
        }
      }
    }

    /// Every capture overlay state, on a stand-in desktop with one window.
    private struct CaptureScrimSection: View {
      private static let window = CGRect(x: 30, y: 22, width: 90, height: 52)
      let increasedContrast: Bool

      var body: some View {
        VStack(alignment: .leading, spacing: Space.s.points) {
          SectionTitle(text: "Capture scrim")
          HStack(spacing: Space.s.points) {
            sample("Idle", CaptureScrim(highlight: nil))
            sample(
              "Window, app known",
              CaptureScrim(
                highlight: CaptureHighlight(rect: Self.window, kind: .window, chip: "Safari · 1440×900")))
          }
          HStack(spacing: Space.s.points) {
            sample(
              "Window, no app name",
              CaptureScrim(highlight: CaptureHighlight(rect: Self.window, kind: .window, chip: "1440×900")))
            sample(
              "Area drag",
              CaptureScrim(
                highlight: CaptureHighlight(
                  rect: CGRect(x: 20, y: 20, width: 60, height: 40), kind: .area, chip: "640×360",
                  anchor: CGPoint(x: 80, y: 60))))
          }
          HStack(spacing: Space.s.points) {
            sample(
              "Too small",
              CaptureScrim(
                highlight: CaptureHighlight(
                  rect: CGRect(x: 60, y: 40, width: 3, height: 2), kind: .area, chip: "Too small",
                  tooSmall: true)))
            sample(
              "Full display",
              CaptureScrim(
                highlight: CaptureHighlight(
                  rect: CGRect(x: 0, y: 0, width: 150, height: 110), kind: .display,
                  chip: "Display · 1512×982")))
          }
          HStack(spacing: Space.s.points) {
            GalleryCaptureFlash(
              title: "After pick (click)", reduceMotion: false, increasedContrast: increasedContrast)
            GalleryCaptureFlash(
              title: "After pick, Reduce Motion", reduceMotion: true, increasedContrast: increasedContrast)
          }
          HStack(spacing: Space.s.points) {
            sample(
              "Video mode",
              CaptureScrim(
                highlight: CaptureHighlight(rect: Self.window, kind: .window, chip: "Safari · 1440×900"),
                edge: .video))
            sample(
              "Video recording",
              CaptureScrim(
                highlight: CaptureHighlight(rect: Self.window, kind: .window), edge: .video, dimmed: false))
          }
          sample(
            "Shown while recording",
            CaptureScrim(
              highlight: CaptureHighlight(
                rect: CGRect(x: 0, y: 0, width: 150, height: 110), kind: .display, chip: "Display · 1512×982"),
              recording: CaptureHighlight(rect: Self.window, kind: .window)))
        }
      }

      private func sample(_ title: String, _ scrim: CaptureScrim) -> some View {
        VStack(alignment: .leading, spacing: Space.xs.points) {
          Text(title).textStyle(.footnote).foregroundStyle(.secondary)
          scrim.increasedContrast(increasedContrast).frame(width: 150, height: 110).background(
            GalleryDesktop())
        }
      }
    }

    /// A stand-in desktop: a tinted backdrop with one window where the samples ring it.
    private struct GalleryDesktop: View {
      var body: some View {
        ZStack(alignment: .topLeading) {
          Color(nsColor: .systemTeal)
          RoundedRectangle(cornerRadius: CaptureStyle.windowRadius, style: .continuous)
            .fill(.background)
            .frame(width: 90, height: 52)
            .offset(x: 30, y: 22)
        }
      }
    }

    /// Flashes the ringed region on each click, as a pick does.
    private struct GalleryCaptureFlash: View {
      let title: String
      let reduceMotion: Bool
      let increasedContrast: Bool
      @State private var flashes = 0
      private let region = CGRect(x: 30, y: 22, width: 90, height: 52)

      var body: some View {
        VStack(alignment: .leading, spacing: Space.xs.points) {
          Text(title).textStyle(.footnote).foregroundStyle(.secondary)
          scrim
        }
      }

      private var scrim: some View {
        CaptureScrim(
          highlight: CaptureHighlight(rect: region, kind: .window, chip: CaptureChipText.added(1)),
          flash: CaptureHighlight(rect: region, kind: .window), flashes: flashes,
          forcesReduceMotion: reduceMotion, increasedContrast: increasedContrast
        )
        .frame(width: 150, height: 110)
        .background(GalleryDesktop())
        .contentShape(Rectangle())
        .onTapGesture { flashes += 1 }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Flash the capture")
      }
    }
  #endif

  private struct PanelsSection: View {
    static let week: [TimePoint] = [420, 1_284, 0, 860, 2_310, 640, 975].enumerated().map { day, words in
      let start = Calendar.current.date(
        byAdding: .day, value: day - 6, to: Calendar.current.startOfDay(for: .now))
      return TimePoint(start: start ?? .now, value: Double(words))
    }

    static let hours: [[Int]] = (0..<7).map { day in
      (0..<24).map { hour in (9...18).contains(hour) && day < 5 ? (hour * 37 + day * 53) % 400 : 0 }
    }

    var body: some View {
      VStack(alignment: .leading, spacing: Space.l.points) {
        SectionTitle(text: "Panels")
        SectionHeader(title: "Cards")
        Columns(minWidth: 140) {
          StatTile(value: "1,284", label: "words today")
          StatTile(value: "42", label: "dictations")
          StatTile(value: "2h 5m", label: "Dictation time", detail: "24s per session") {
            Tag("+12.3%", systemImage: "arrow.up.right", tint: .success)
          }
        }
        ForEach([TimeChart<EmptyView>.Style.area, .bars], id: \.self) { style in
          Card {
            TimeChart(
              "Words by day", points: Self.week, unit: .day, style: style, noun: "words",
              detail: "6,489 words in total", emptyText: "No dictation yet")
          }
        }
        Card {
          WeekHeatmap("When you dictate", values: Self.hours, noun: "words", emptyText: "No dictation yet")
        }
        SectionHeader(title: "Empty state", detail: "Native ContentUnavailableView")
        Card {
          ContentUnavailableView {
            Label("No dictations yet", systemImage: "waveform")
          } description: {
            Text("Hold the shortcut and speak.")
          } actions: {
            Button("Set Shortcut") {}.appButton(.secondary, size: .small)
          }
        }
        SectionHeader(title: "Setting row", detail: "The control centers against both lines")
        SettingRow("Theme", subtitle: "Follows the system unless you pick one.") {
          Picker("Theme", selection: .constant(0)) {
            Text("System").tag(0)
            Text("Light").tag(1)
            Text("Dark").tag(2)
          }
          .pickerStyle(.segmented)
          .labelsHidden()
        }
        SectionHeader(title: "Banners")
        Banner(
          tone: .info, title: "New model available",
          message: "Parakeet v3 is faster on long phrases.")
        Banner(
          tone: .attention, title: "Accessibility is off",
          message: "OpenVocally needs it to paste into other apps."
        ) {
          Button("Open Settings") {}.appButton(.primary, size: .small)
          Button("Later") {}.appButton(.quiet, size: .small)
        }
      }
    }
  }

  private struct MotionSection: View {
    @State private var reduceMotion = false

    var body: some View {
      VStack(alignment: .leading, spacing: Space.m.points) {
        HStack(spacing: Space.l.points) {
          SectionTitle(text: "Motion")
          Toggle("Preview Reduce Motion", isOn: $reduceMotion)
        }
        ForEach(Motion.allCases, id: \.self) { motion in
          MotionRow(motion: motion, reduceMotion: reduceMotion)
            .id("\(motion.rawValue)-\(reduceMotion)")
        }
      }
    }
  }

  private struct GalleryConfetti: View {
    @State private var bursts = 0

    var body: some View {
      Button("Fire") { bursts += 1 }
        .appButton()
        .frame(width: 360, height: 200, alignment: .bottom)
        .overlay { ConfettiBurst(trigger: bursts) }
    }
  }

  /// Confirms without touching the pasteboard.
  private struct GalleryCopyButton: View {
    let showsTitle: Bool
    @State private var copied = false

    var body: some View {
      CopyButton("Copy", showsTitle: showsTitle, copied: $copied) { true }
    }
  }

  private struct MotionRow: View {
    let motion: Motion
    let reduceMotion: Bool
    @State private var expanded = false

    var body: some View {
      HStack(spacing: Space.l.points) {
        VStack(alignment: .leading, spacing: Space.xxs.points) {
          Text(motion.rawValue).textStyle(.headline)
          Text(purpose).textStyle(.callout).foregroundStyle(.secondary)
        }
        .frame(width: 360, alignment: .leading)
        demo.frame(width: 180, alignment: .leading)
        Button("Play") {
          withAnimation(motion.resolved(reduceMotion: reduceMotion)) { expanded.toggle() }
        }
      }
    }

    @ViewBuilder private var demo: some View {
      if reduceMotion {
        ZStack(alignment: .leading) {
          bar(width: 48).opacity(expanded ? 0 : 1)
          bar(width: 160).opacity(expanded ? 1 : 0)
        }
      } else {
        bar(width: expanded ? 160 : 48)
      }
    }

    private func bar(width: CGFloat) -> some View {
      Capsule().fill(.token(.accent)).frame(width: width, height: Space.xxl.points)
    }

    private var purpose: String {
      switch motion {
      case .grow: "The notch appears, or grows for a result."
      case .shrink: "The notch shrinks or leaves. No overshoot."
      case .keyboard: "The notch answers a key press. Instant under Reduce Motion."
      case .content: "Notch content changes within one size."
      case .meter: "Notch meter bars follow the microphone. Frozen under Reduce Motion."
      case .windowReveal: "A banner or row appears in a window."
      case .windowUnfold: "A row or section opens in place."
      case .press: "A pressed control shrinks a little. Dims under Reduce Motion."
      case .confirm: "Copy turns into a green checkmark."
      case .confirmEnd: "The checkmark goes back, faster than it came."
      case .keyCap: "A held key's cap fades in and sits slightly smaller."
      case .onboardingIntro: "The welcome's icon, title and tagline arrive in turn."
      case .onboardingStep: "An onboarding step slides in from the trailing side."
      case .onboardingExit: "The step that leaves, faster than the one that arrives."
      case .hoverExpand: "A control widens in place on hover. No bounce."
      case .lift: "A capture tile lifts 1 pt under the pointer."
      case .slide: "A selection slides to the clicked item. Keys jump."
      case .collapse: "A removed row fades and the rows below close up."
      }
    }
  }

  /// Every dictation scene through the dictation notch's view at the simulated notch's size, in
  /// two columns so all of them fit the gallery window. The Reduce Motion variant is its own
  /// section, because both side by side are wider than any display.
  private struct NotchColumn: View {
    let title: String
    let reduceMotion: Bool

    private struct Sample: Identifiable {
      let id: String
      let phases: [DictationPhase]
      var waitingForMicrophone = false
    }

    private static let bands: [Float] = (0..<20).map { band in
      Float(max(0.05, 0.9 - abs(Double(band) - 9.5) / 11))
    }

    static let phases: [(String, DictationPhase)] = [
      ("starting", .starting(.pushToTalk)),
      ("recording", .recording(.toggle)),
      ("stopping", .stopping),
      ("transcribing", .transcribing),
      ("pasting", .pasting),
      ("complete", .complete),
      ("manual paste", .awaitingManualPaste(until: HostTime.now().advanced(by: .seconds(10)))),
      ("manual paste expired", .failed(.manualPasteExpired)),
      ("nothing to paste", .failed(.nothingToPaste)),
      ("microphone denied", .failed(.microphonePermissionDenied)),
      ("no input device", .failed(.captureError(.noInputDevice))),
      ("start timed out", .failed(.captureError(.startTimedOut))),
      ("stop timed out", .failed(.captureError(.stopTimedOut))),
      ("device lost", .failed(.captureError(.deviceLost))),
      ("capture failed", .failed(.captureError(.captureFailed))),
      ("transcription error", .failed(.transcriptionError)),
      ("no speech", .failed(.noSpeech)),
      ("model not installed", .failed(.modelNotInstalled)),
      ("paste not supported", .failed(.pasteNotSupported)),
      ("paste permission denied", .failed(.pastePermissionDenied)),
      ("paste runtime error", .failed(.pasteRuntimeError)),
    ]

    private static let samples: [Sample] =
      [Sample(id: "connecting", phases: [.starting(.pushToTalk)], waitingForMicrophone: true)]
      + Self.phases.map { name, phase in
        Sample(id: name, phases: [.recording(.toggle), phase])
      }

    var body: some View {
      let half = (Self.samples.count + 1) / 2
      VStack(alignment: .leading, spacing: Space.m.points) {
        Text(title).textStyle(.title3).fontWeight(.semibold)
        SectionTitle(text: reduceMotion ? "Notch, Reduce Motion" : "Notch")
        HStack(alignment: .top, spacing: Space.m.points) {
          ForEach([Self.samples.prefix(half), Self.samples.dropFirst(half)], id: \.startIndex) { samples in
            VStack(alignment: .leading, spacing: Space.s.points) {
              ForEach(samples) { sample in
                VStack(alignment: .leading, spacing: Space.xxs.points) {
                  Text(sample.id).textStyle(.caption).foregroundStyle(.secondary)
                  NotchFramePreview(
                    phases: sample.phases, waitingForMicrophone: sample.waitingForMicrophone,
                    bands: Self.bands, reduceMotion: reduceMotion)
                }
              }
            }
          }
        }
      }
      .padding(Space.l)
      .fixedSize()
      .background(.token(.windowBackground))
    }
  }
#endif
