#if DEBUG && FEATURE_CAPTURE
  import AppKit
  import DesignSystem
  import DictationCore
  import Overlay
  import Paste
  import SwiftUI

  struct CapturePillSection: View {
    private static let sampleShot = CaptureStripSection.sample(width: 64, height: 40)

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

  struct CaptureStripSection: View {
    let increasedContrast: Bool

    private struct Sample {
      let width: CGFloat
      let height: CGFloat
      let color: NSColor
      let source: String?
      var video: Duration?
      var missing = false
    }

    private static let samples: [Sample] = [
      Sample(width: 1600, height: 1000, color: .systemTeal, source: "Xcode"),
      Sample(width: 1200, height: 900, color: .systemOrange, source: "Safari"),
      Sample(width: 1920, height: 1080, color: .systemPurple, source: nil, video: .seconds(42)),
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

  /// The capture bar in Screenshot and Video, with the ⌘-held keycap badges, on the column's
  /// window and on a light page, where its glass is hardest to read.
  struct CaptureBarSection: View {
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
  struct LightPage: View {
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
  struct CaptureStopWingSection: View {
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
  struct CaptureScrimSection: View {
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
  struct GalleryDesktop: View {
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
  struct GalleryCaptureFlash: View {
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
