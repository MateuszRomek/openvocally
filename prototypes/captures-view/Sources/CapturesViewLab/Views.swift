import AppKit
import SwiftUI

/// Copied from OpenVocallyKit's DesignSystem (Space, Radius, LineSpacing.reading, IconSize.detail).
enum Space {
  static let xxs: CGFloat = 2
  static let xs: CGFloat = 4
  static let s: CGFloat = 8
  static let m: CGFloat = 12
  static let l: CGFloat = 16
}
enum Radius {
  static let small: CGFloat = 6
  static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: small, style: .continuous) }
}
let readingLineSpacing: CGFloat = 4
let detailIcon: CGFloat = 32
let paneWidth: CGFloat = 360
let rowHeight: CGFloat = 72
let rowMaxWidth: CGFloat = 200
let rowMinWidth: CGFloat = 48
let hoverAnimation = Animation.easeOut(duration: 0.12)

enum Variant: String, CaseIterable, Identifiable {
  case A, B, C, D
  var id: Self { self }
  var label: String {
    switch self {
    case .A: "A · Current"
    case .B: "B · Single row"
    case .C: "C · Grid"
    case .D: "D · Chips"
    }
  }
}

@Observable final class LabModel {
  var variant = Variant.B
  var state = DemoState.three
  var dark = true {
    didSet { window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
  }
  var contrast = false
  var expanded = false
  var hover: Int?
  var focus: Int?
  var quickLook: Int?
  @ObservationIgnored weak var window: NSWindow?

  var items: [Capture] { Library.items(state) }
  var increaseContrast: Bool {
    contrast || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
  }
}

// MARK: Detail pane

struct DetailPreview: View {
  @Environment(LabModel.self) private var model

  static let text = """
    The checkout button jumps when the price loads. I think the skeleton row is two points \
    shorter than the real one. I grabbed the editor, the staging page and a recording of it \
    happening, so can you take a look before the release cut this afternoon?
    """

  var body: some View {
    let items = model.items
    VStack(alignment: .leading, spacing: 0) {
      header
        .padding(.horizontal, Space.l)
        .padding(.top, Space.m)
        .padding(.bottom, Space.s)
      ScrollView {
        Text(Self.text)
          .font(.body)
          .lineSpacing(readingLineSpacing)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, Space.l)
          .padding(.vertical, Space.s)
        captures(items)
      }
      Text("0:18 · 52 words · 173 wpm · Push to talk")
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.s)
    }
    .frame(width: paneWidth, height: 600)
    .background(Color(nsColor: .windowBackgroundColor))
    .overlay {
      if let index = model.quickLook, items.indices.contains(index), !items[index].missing {
        QuickLookOverlay(item: items[index]) { model.quickLook = nil }
      }
    }
    .environment(\.increaseContrast, model.increaseContrast)
  }

  @ViewBuilder private func captures(_ items: [Capture]) -> some View {
    switch model.variant {
    case .A:
      BaselineStrip(items: items)
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.s)
    case .B:
      CaptureRow(items: items)
    case .C:
      CaptureGrid(items: items)
    case .D:
      if model.expanded {
        CaptureRow(items: items)
      } else {
        ChipRow(items: items) { model.expanded = true }
      }
    }
  }

  private var header: some View {
    HStack(alignment: .center, spacing: Space.s) {
      RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(LinearGradient(colors: [.green, .mint], startPoint: .top, endPoint: .bottom))
        .overlay { Image(systemName: "bubble.left.fill").foregroundStyle(.white) }
        .frame(width: detailIcon, height: detailIcon)
      VStack(alignment: .leading, spacing: Space.xxs) {
        Text("Messages").font(.headline).lineLimit(1)
        Text("Today at 14:32").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
      }
      Spacer(minLength: Space.s)
      HStack(spacing: Space.xs) {
        ForEach(["doc.on.doc", "trash", "xmark"], id: \.self) { symbol in
          Image(systemName: symbol)
            .foregroundStyle(.secondary)
            .frame(width: 24, height: 24)
        }
      }
    }
  }
}

extension EnvironmentValues {
  @Entry var increaseContrast = false
}

// MARK: A · Current

/// The shipping strip, reproduced: every video as a 16:10 player, then the screenshots.
struct BaselineStrip: View {
  let items: [Capture]

  var body: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      ForEach(items.filter { $0.kind == .video }) { FakePlayer(item: $0) }
      let shots = items.filter { $0.kind == .image }
      if !shots.isEmpty {
        ScrollView(.horizontal) {
          HStack(spacing: Space.s) {
            ForEach(shots) { item in
              Group {
                if let image = item.image {
                  Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                } else {
                  Image(systemName: "photo").foregroundStyle(.secondary)
                    .frame(width: rowHeight * 1.6)
                }
              }
              .frame(height: rowHeight)
              .clipShape(.rect(cornerRadius: Radius.small))
              .overlay(RoundedRectangle(cornerRadius: Radius.small).strokeBorder(.separator))
            }
          }
        }
        .scrollIndicators(.never)
      }
    }
  }
}

private struct FakePlayer: View {
  let item: Capture

  var body: some View {
    ZStack {
      Color(white: 0.22)
      if let image = item.image {
        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
      } else {
        Circle().fill(Color(white: 0.8)).frame(width: 70, height: 70)
          .overlay { Image(systemName: "play.slash.fill").font(.title).foregroundStyle(Color(white: 0.4)) }
      }
      VStack {
        Spacer()
        HStack(spacing: Space.s) {
          Image(systemName: "play.fill")
          Text(item.missing ? "--:--" : "0:00")
          Capsule().fill(.white.opacity(0.3)).frame(height: 4)
          Text(item.missing ? "--:--" : "0:42")
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.white.opacity(0.8))
        .padding(.horizontal, Space.m)
        .frame(height: 30)
        .background(.black.opacity(0.45), in: Capsule())
        .padding(Space.xs)
      }
    }
    .aspectRatio(16 / 10, contentMode: .fit)
  }
}

// MARK: Shared pieces

struct SectionLabel: View {
  let count: Int
  var body: some View {
    Text("Captures · \(count)")
      .font(.subheadline.weight(.medium))
      .monospacedDigit()
      .foregroundStyle(.secondary)
      .padding(.horizontal, Space.l)
  }
}

/// A horizontal row that bleeds to the pane edges and fades the side that has more content.
struct FadingRow<Content: View>: View {
  @ViewBuilder let content: Content
  @State private var edges = Edges()

  struct Edges: Equatable {
    var leading = false
    var trailing = false
  }

  private let fade: CGFloat = 24

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: Space.s) { content }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.xs)
    }
    .scrollIndicators(.never)
    .onScrollGeometryChange(for: Edges.self) { geometry in
      Edges(
        leading: geometry.contentOffset.x > 1,
        trailing: geometry.contentOffset.x + geometry.containerSize.width < geometry.contentSize.width - 1)
    } action: { _, new in
      edges = new
    }
    .mask {
      HStack(spacing: 0) {
        LinearGradient(colors: [edges.leading ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
          .frame(width: fade)
        Color.black
        LinearGradient(colors: [.black, edges.trailing ? .clear : .black], startPoint: .leading, endPoint: .trailing)
          .frame(width: fade)
      }
    }
  }
}

// MARK: B · Single row

struct CaptureRow: View {
  let items: [Capture]

  var body: some View {
    VStack(alignment: .leading, spacing: Space.xs) {
      SectionLabel(count: items.count)
      FadingRow {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          Tile(item: item, index: index, layout: .row)
        }
      }
    }
    .padding(.top, Space.s)
    .padding(.bottom, Space.s)
  }
}

// MARK: C · Grid

struct CaptureGrid: View {
  let items: [Capture]
  @Environment(LabModel.self) private var model
  private static let limit = 6

  var body: some View {
    let shown = model.expanded ? items : Array(items.prefix(Self.limit))
    VStack(alignment: .leading, spacing: Space.s) {
      SectionLabel(count: items.count)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.s)], spacing: Space.s) {
        ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
          Tile(item: item, index: index, layout: .grid)
        }
      }
      .padding(.horizontal, Space.l)
      if items.count > Self.limit && !model.expanded {
        Button("Show \(items.count - Self.limit) more") { model.expanded = true }
          .buttonStyle(.borderless)
          .font(.subheadline)
          .padding(.horizontal, Space.l)
      }
    }
    .padding(.top, Space.s)
    .padding(.bottom, Space.m)
  }
}

// MARK: D · Chips

struct ChipRow: View {
  let items: [Capture]
  let expand: () -> Void
  @Environment(\.increaseContrast) private var contrast

  var body: some View {
    VStack(alignment: .leading, spacing: Space.xs) {
      SectionLabel(count: items.count)
      FadingRow {
        ForEach(items) { item in
          Button(action: expand) {
            HStack(spacing: Space.xs) {
              Image(systemName: item.kind == .video ? "video" : "photo")
                .font(.caption)
                .foregroundStyle(.secondary)
              Text(item.name).font(.callout).lineLimit(1)
                .strikethrough(item.missing)
                .foregroundStyle(item.missing ? .secondary : .primary)
              Text(item.detail).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, Space.s)
            .frame(height: 24)
            .background(.primary.opacity(0.06), in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(contrast ? 0.45 : 0.1)))
            .contentShape(Capsule())
          }
          .buttonStyle(.plain)
          .help("Show captures")
        }
      }
    }
    .padding(.top, Space.s)
    .padding(.bottom, Space.s)
  }
}

// MARK: Tile

struct Tile: View {
  enum Layout { case row, grid }

  let item: Capture
  let index: Int
  let layout: Layout

  @Environment(LabModel.self) private var model
  @Environment(\.increaseContrast) private var contrast
  @State private var hovering = false
  @FocusState private var focused: Bool

  private var lifted: Bool { !item.missing && (hovering || model.hover == index) }
  private var ringed: Bool { focused || model.focus == index }
  private var shape: RoundedRectangle { Radius.shape }

  private var rowWidth: CGFloat {
    item.missing ? rowHeight * 1.4 : min(max(rowHeight * item.aspect, rowMinWidth), rowMaxWidth)
  }

  var body: some View {
    framed
      .clipShape(shape)
      .overlay { shape.fill(.white.opacity(lifted ? 0.1 : 0)) }
      .overlay { shape.strokeBorder(.primary.opacity(contrast ? 0.5 : 0.12), lineWidth: contrast ? 1 : 0.5) }
      .overlay(alignment: .bottomLeading) { if item.kind == .video && !item.missing { badge } }
      .shadow(color: .black.opacity(lifted ? 0.28 : 0), radius: lifted ? 6 : 0, y: lifted ? 2 : 0)
      .offset(y: lifted ? -1 : 0)
      .animation(hoverAnimation, value: lifted)
      .overlay {
        RoundedRectangle(cornerRadius: Radius.small + 3, style: .continuous)
          .strokeBorder(Color.accentColor, lineWidth: contrast ? 3 : 2)
          .padding(-3)
          .opacity(ringed ? 1 : 0)
      }
      .contentShape(shape)
      .onHover { hovering = $0 }
      .focusable()
      .focused($focused)
      .focusEffectDisabled()
      .onKeyPress(.space) {
        guard !item.missing else { return .ignored }
        model.quickLook = model.quickLook == index ? nil : index
        return .handled
      }
      .onTapGesture {
        if !item.missing { NSWorkspace.shared.open(item.file) }
      }
      .onDrag { item.missing ? NSItemProvider() : (NSItemProvider(contentsOf: item.file) ?? NSItemProvider()) }
      .help(item.missing ? "\(item.name) was deleted" : item.name)
      .accessibilityElement()
      .accessibilityLabel(item.missing ? "\(item.name), deleted" : item.name)
      .accessibilityAddTraits(.isButton)
  }

  @ViewBuilder private var framed: some View {
    switch layout {
    case .row:
      thumb.frame(width: rowWidth, height: rowHeight, alignment: .topLeading)
    case .grid:
      Color.clear.aspectRatio(4 / 3, contentMode: .fit).overlay(alignment: .topLeading) { thumb }
    }
  }

  @ViewBuilder private var thumb: some View {
    if let image = item.image {
      Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
    } else {
      ZStack {
        shape.fill(.primary.opacity(0.04))
        VStack(spacing: Space.xxs) {
          Image(systemName: item.kind == .video ? "video.slash" : "photo")
            .foregroundStyle(.tertiary)
            .frame(height: 16)
          Text("File deleted").font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }

  private var badge: some View {
    HStack(spacing: Space.xxs) {
      Image(systemName: "play.fill").font(.system(size: 7, weight: .bold))
      Text(item.duration ?? "").font(.caption2.weight(.semibold)).monospacedDigit()
    }
    .foregroundStyle(.white)
    .padding(.horizontal, 5)
    .padding(.vertical, Space.xxs)
    .background(.black.opacity(contrast ? 0.85 : 0.6), in: Capsule())
    .padding(Space.xs)
  }
}

// MARK: Quick Look (faked)

struct QuickLookOverlay: View {
  let item: Capture
  let close: () -> Void
  @State private var shown = false

  var body: some View {
    ZStack {
      Color.black.opacity(0.55).onTapGesture(perform: close)
      VStack(spacing: Space.s) {
        if let image = item.image {
          Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            .clipShape(.rect(cornerRadius: 8))
            .overlay {
              if item.kind == .video {
                Circle().fill(.black.opacity(0.5)).frame(width: 48, height: 48)
                  .overlay { Image(systemName: "play.fill").font(.title2).foregroundStyle(.white) }
              }
            }
            .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
        }
        Text(item.kind == .video ? "\(item.name) · \(item.duration ?? "")" : item.name)
          .font(.callout.weight(.medium))
          .foregroundStyle(.white)
      }
      .padding(Space.l)
      .scaleEffect(shown ? 1 : 0.96)
      .opacity(shown ? 1 : 0)
    }
    .onAppear { withAnimation(.easeOut(duration: 0.15)) { shown = true } }
    .onExitCommand(perform: close)
  }
}
