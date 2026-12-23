#if DEBUG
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
        SectionHeader(title: "List beside the pill", detail: "Rest, row hovered, more than four")
        ForEach([(2, nil), (3, "2"), (6, nil)] as [(Int, String?)], id: \.0) { count, hovered in
          CaptureDropList(Self.items(count, latestVideo: true), hoveredRow: hovered, reduceMotion: false)
            .surface(.notch, in: Radius.panel.shape)
            .environment(\.colorScheme, .dark)
        }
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
    private static let area = CGRect(x: 14, y: 12, width: 110, height: 60)
    let increasedContrast: Bool

    var body: some View {
      VStack(alignment: .leading, spacing: Space.s.points) {
        SectionTitle(text: "Capture scrim")
        sample("Open", nil, pointer: CGPoint(x: 60, y: 40))
        sample("Area drag", Self.area, pointer: CGPoint(x: 124, y: 72))
        sample("Video, area drag", Self.area, mode: .video, pointer: CGPoint(x: 124, y: 72))
        sample(
          "Too small, flipped at the corner", CGRect(x: 281, y: 103, width: 2, height: 2), tooSmall: true,
          pointer: CGPoint(x: 283, y: 105))
        frame(
          "Video recording",
          CaptureScrim(area: Self.area, mode: .video, dimmed: false, increasedContrast: increasedContrast))
        GalleryCaptureFlash(
          title: "After pick (click)", reduceMotion: false, increasedContrast: increasedContrast)
        GalleryCaptureFlash(
          title: "After pick, Reduce Motion", reduceMotion: true, increasedContrast: increasedContrast)
      }
    }

    private func sample(
      _ title: String, _ area: CGRect?, tooSmall: Bool = false, mode: CaptureStyle.Mode = .screenshot,
      pointer: CGPoint
    ) -> some View {
      frame(
        title,
        ZStack {
          CaptureScrim(
            area: area, tooSmall: tooSmall, mode: mode, increasedContrast: increasedContrast)
          CapturePointerLabel(
            mode: mode, keyLabel: "⌥S", pointer: pointer, area: area?.size, tooSmall: tooSmall,
            increasedContrast: increasedContrast)
        })
    }

    private func frame(_ title: String, _ content: some View) -> some View {
      VStack(alignment: .leading, spacing: Space.xs.points) {
        Text(title).textStyle(.footnote).foregroundStyle(.secondary)
        content.frame(width: 290, height: 130).background(GalleryDesktop())
      }
    }
  }

  /// A stand-in desktop: a tinted backdrop with one window.
  struct GalleryDesktop: View {
    var body: some View {
      ZStack(alignment: .topLeading) {
        Color(nsColor: .systemTeal)
        Radius.card.shape
          .fill(.background)
          .frame(width: 180, height: 84)
          .offset(x: 30, y: 22)
      }
    }
  }

  /// Flashes the picked area on each click, as a screenshot does.
  struct GalleryCaptureFlash: View {
    let title: String
    let reduceMotion: Bool
    let increasedContrast: Bool
    @State private var flash: CGRect?

    var body: some View {
      VStack(alignment: .leading, spacing: Space.xs.points) {
        Text(title).textStyle(.footnote).foregroundStyle(.secondary)
        CaptureScrim(
          area: nil, flash: flash, forcesReduceMotion: reduceMotion, increasedContrast: increasedContrast
        )
        .frame(width: 290, height: 130)
        .background(GalleryDesktop())
        .contentShape(Rectangle())
        .onTapGesture {
          flash = nil
          Task { flash = CGRect(x: 30, y: 22, width: 180, height: 84) }
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Flash the capture")
      }
    }
  }
#endif
