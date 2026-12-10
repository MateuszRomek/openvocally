import AppKit
import SwiftUI

struct Capture: Identifiable, Equatable {
  let id = UUID()
  let source: String
  let video: Duration?
  let image: NSImage
  var aspect: CGFloat { image.size.width / max(image.size.height, 1) }
}

enum Fake {
  static let sources = ["Safari", "Xcode", "Figma", "Mail", "Notes", "Terminal", "Slack"]

  static func image(_ seed: Int, size: NSSize) -> NSImage {
    NSImage(size: size, flipped: true) { rect in
      let hue = CGFloat(seed * 47 % 360) / 360
      NSGradient(
        starting: NSColor(hue: hue, saturation: 0.45, brightness: 0.55, alpha: 1),
        ending: NSColor(hue: hue + 0.08, saturation: 0.5, brightness: 0.25, alpha: 1))?.draw(in: rect, angle: 60)
      let w = rect.insetBy(dx: rect.width * 0.12, dy: rect.height * 0.14)
      NSColor(white: 0.96, alpha: 1).setFill()
      NSBezierPath(roundedRect: w, xRadius: 6, yRadius: 6).fill()
      NSColor(white: 0.85, alpha: 1).setFill()
      NSRect(x: w.minX, y: w.minY, width: w.width, height: w.height * 0.12).fill()
      NSColor(white: 0.7, alpha: 1).setFill()
      for line in 0..<5 {
        let y = w.minY + w.height * (0.25 + CGFloat(line) * 0.13)
        NSRect(x: w.minX + w.width * 0.08, y: y, width: w.width * (0.5 + CGFloat((seed + line) % 3) * 0.12), height: w.height * 0.05).fill()
      }
      return true
    }
  }

  static func captures(_ n: Int, latestVideo: Bool = false) -> [Capture] {
    (0..<n).map { i in
      let video = latestVideo && i == n - 1
      let size = i % 3 == 1 ? NSSize(width: 600, height: 760) : NSSize(width: 1440, height: 900)
      return Capture(
        source: video ? "Recording" : sources[i % sources.count], video: video ? .seconds(42) : nil,
        image: image(i + 1, size: size))
    }
  }
}

enum P {
  static let width: CGFloat = 280
  static let thumbHeight: CGFloat = 32
  static let thumbSlot: CGFloat = 56
  static let rowHeight: CGFloat = 40
  static let maxRows = 5
  static let listPadding: CGFloat = 6
  static let pillHeight: CGFloat = 24
  static let radius: CGFloat = 12
  static let spring = Animation.spring(response: 0.3, dampingFraction: 1)
  static let collapse = Animation.easeOut(duration: 0.2)
}

struct Thumb: View {
  let capture: Capture
  let height: CGFloat
  var maxWidth: CGFloat = .infinity
  var width: CGFloat?
  var body: some View {
    Image(nsImage: capture.image).resizable().aspectRatio(contentMode: .fill)
      .frame(width: width ?? min(height * capture.aspect, maxWidth), height: height)
      .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
      .overlay {
        if capture.video != nil {
          Image(systemName: "play.fill").font(.system(size: max(6, height * 0.3), weight: .bold))
            .foregroundStyle(.white)
            .frame(width: max(11, height * 0.6), height: max(11, height * 0.6))
            .background(Circle().fill(.black.opacity(0.55)))
        }
      }
  }
}

/// The notch pill: thumbnail of the latest capture and the count; hover springs it open into the list.
struct NotchPill: View {
  @Binding var captures: [Capture]
  var forceHover = false
  var trashHover: Int?
  @State private var hovering = false

  private var open: Bool { (hovering || forceHover) && !captures.isEmpty }

  var body: some View {
    ZStack(alignment: .top) {
      if open {
        list.transition(.opacity)
      } else if let last = captures.last {
        HStack(spacing: 4) {
          Thumb(capture: last, height: 16, width: 20)
          Text(captures.count, format: .number).font(.system(size: 12, weight: .medium)).monospacedDigit()
            .contentTransition(.numericText())
        }
        .padding(.horizontal, 8)
        .frame(height: P.pillHeight)
        .transition(.opacity)
      }
    }
    .background(RoundedRectangle(cornerRadius: P.radius, style: .continuous).fill(.black))
    .clipShape(RoundedRectangle(cornerRadius: P.radius, style: .continuous))
    .onHover { hovering = $0 }
    .animation(P.spring, value: open)
    .environment(\.colorScheme, .dark)
  }

  private var list: some View {
    ScrollView(.vertical) {
      VStack(spacing: 0) {
        ForEach(Array(captures.enumerated()), id: \.element.id) { index, capture in
          Row(number: index + 1, capture: capture, forceTrash: trashHover == index + 1) {
            withAnimation(P.collapse) { captures.removeAll { $0.id == capture.id } }
          }
          .transition(.opacity)
        }
      }
      .padding(P.listPadding)
    }
    .scrollIndicators(captures.count > P.maxRows ? .automatic : .never)
    .scrollBounceBehavior(.basedOnSize)
    .frame(width: P.width, height: CGFloat(min(captures.count, P.maxRows)) * P.rowHeight + P.listPadding * 2)
  }
}

struct Row: View {
  let number: Int
  let capture: Capture
  let forceTrash: Bool
  let remove: () -> Void
  @State private var trashHovering = false

  var body: some View {
    let hot = trashHovering || forceTrash
    HStack(spacing: 10) {
      Thumb(capture: capture, height: P.thumbHeight, maxWidth: P.thumbSlot)
        .frame(width: P.thumbSlot, alignment: .leading)
      (Text("\(number)").foregroundStyle(.primary)
        + Text(" · \(capture.source)\(capture.video.map { " · " + $0.formatted(.time(pattern: .minuteSecond)) } ?? "")")
        .foregroundStyle(.secondary))
        .font(.system(size: 13)).lineLimit(1)
      Spacer(minLength: 0)
      Button(action: remove) {
        Image(systemName: "trash").font(.system(size: 13, weight: .medium))
          .foregroundStyle(hot ? AnyShapeStyle(S.redText) : AnyShapeStyle(.secondary))
          .frame(width: 28, height: 28)
          .background(RoundedRectangle(cornerRadius: S.itemRadius).fill(hot ? S.red.opacity(0.16) : .clear))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .onHover { trashHovering = $0 }
      .help("Remove")
    }
    .padding(.horizontal, 6)
    .frame(height: P.rowHeight)
  }
}

/// The existing Stop wing, collapsed, for reference while a video records.
struct StopWing: View {
  var body: some View {
    HStack(spacing: 6) {
      ZStack {
        Circle().fill(S.red.opacity(0.18)).frame(width: 20, height: 20)
        RoundedRectangle(cornerRadius: 2.5).fill(S.red).frame(width: 10, height: 10)
      }
      Text("0:42").font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(S.redText)
    }
    .padding(.horizontal, 12)
    .frame(minWidth: 64, minHeight: 32)
    .background(Capsule().fill(.black))
  }
}

/// A dark desktop crop with a fake notch; the pill hangs under it, top-anchored in a fixed frame.
struct NotchScene: View {
  @Binding var captures: [Capture]
  var recording = false
  var forceHover = false
  var trashHover: Int?

  var body: some View {
    ZStack(alignment: .top) {
      LinearGradient(colors: [Color(white: 0.16), Color(red: 0.1, green: 0.12, blue: 0.2)], startPoint: .top, endPoint: .bottom)
      UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10).fill(.black)
        .frame(width: 200, height: 32)
      VStack(spacing: 6) {
        if recording { StopWing() }
        NotchPill(captures: $captures, forceHover: forceHover, trashHover: trashHover)
      }
      .padding(.top, 38)
    }
    .frame(width: 420, height: 340)
  }
}
