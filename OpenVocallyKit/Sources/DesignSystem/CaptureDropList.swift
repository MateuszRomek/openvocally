import AppKit
import SwiftUI

enum CaptureDropListStyle {
  static let width: CGFloat = 172
  static let rowHeight: CGFloat = 40
  static let maxRows = 4
  /// How much of the next row a scrolling list shows, faded so no word is cut.
  static let peek: CGFloat = 26
  static let fade: CGFloat = 32
  static let padding: CGFloat = 6
  static let thumb = CGSize(width: 46, height: 30)
  static let thumbRadius: CGFloat = 7
  static let playDot: CGFloat = 18
  static let playGlyph: CGFloat = 9
  static let playFill = 0.55
  static let rowSpacing: CGFloat = 9
  static let rowPadding: CGFloat = 5
  static let rowRadius: CGFloat = 12
  static let rowHover = 0.1
  static let trashSize: CGFloat = 28
  static let trash = 0.7
}

/// The captures of a running dictation, in the opened drop beside the pill: a thumbnail, the
/// source and a video's length. The row under the pointer trades the length for its trash. The
/// caller draws the black shape around it.
public struct CaptureDropList: View {
  public struct Item: Identifiable, Equatable {
    public let id: String
    let thumbnail: NSImage?
    let video: Duration?
    let source: String?

    /// `video` is a video's recorded length, nil for a screenshot.
    public init(id: String, thumbnail: NSImage?, video: Duration? = nil, source: String? = nil) {
      self.id = id
      self.thumbnail = thumbnail
      self.video = video
      self.source = source
    }
  }

  /// The longer side to load a thumbnail at. At 2x it fills the width of a capture up to three times
  /// as wide as it is high.
  public static let thumbnailPixels: CGFloat = 184

  let items: [Item]
  let hoveredRow: String?
  let reduceMotion: Bool
  let holdsHover: Bool
  let remove: (String) -> Void
  @State private var edges: ScrollEdges
  /// One for the whole list, because SwiftUI keeps the last row hovered when a window that let the
  /// pointer go reports its return without an exit.
  @State private var hover: Hover?

  fileprivate struct Hover: Equatable {
    let row: String
    var isOnTrash = false
  }

  /// `remove` gets the trashed item's id. `hoveredRow` pins a row's hover, for the Design Gallery.
  /// `holdsHover` keeps the lit row as it is, wherever the pointer goes.
  public init(
    _ items: [Item], hoveredRow: String? = nil, reduceMotion: Bool, holdsHover: Bool = false,
    remove: @escaping (String) -> Void = { _ in }
  ) {
    self.items = items
    self.hoveredRow = hoveredRow
    self.reduceMotion = reduceMotion
    self.holdsHover = holdsHover
    self.remove = remove
    _edges = State(initialValue: ScrollEdges(trailing: items.count > CaptureDropListStyle.maxRows))
  }

  public var body: some View {
    let size = Self.size(rows: items.count)
    ScrollView(.vertical) {
      VStack(spacing: 0) {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          CaptureDropRow(
            number: index + 1, item: item, isPinned: hoveredRow == item.id,
            hover: Binding {
              hover
            } set: {
              if !holdsHover { hover = $0 }
            }
          ) {
            remove(item.id)
          }
          .transition(.opacity)
        }
      }
      .padding(CaptureDropListStyle.padding)
      .animation(reduceMotion ? nil : Motion.collapse.animation, value: items.map(\.id))
    }
    .scrollIndicators(.never)
    .scrollBounceBehavior(.basedOnSize)
    .mask { fadeMask }
    .onScrollGeometryChange(for: ScrollEdges.self) { geometry in
      ScrollEdges(
        offset: geometry.contentOffset.y, visible: geometry.containerSize.height,
        content: geometry.contentSize.height)
    } action: { _, new in
      edges = new
    }
    .frame(width: size.width, height: size.height)
  }

  private var fadeMask: some View {
    VStack(spacing: 0) {
      LinearGradient(
        colors: [edges.leading ? .clear : .black, .black], startPoint: .top, endPoint: .bottom
      )
      .frame(height: CaptureDropListStyle.fade)
      Color.black
      LinearGradient(
        colors: [.black, edges.trailing ? .clear : .black], startPoint: .top, endPoint: .bottom
      )
      .frame(height: CaptureDropListStyle.fade)
    }
  }

  /// Up to four rows. Past that it scrolls, and the start of the next row says so.
  public static func size(rows: Int) -> CGSize {
    CGSize(
      width: CaptureDropListStyle.width,
      height: CGFloat(min(rows, CaptureDropListStyle.maxRows)) * CaptureDropListStyle.rowHeight
        + (rows > CaptureDropListStyle.maxRows
          ? CaptureDropListStyle.padding + CaptureDropListStyle.peek : 2 * CaptureDropListStyle.padding))
  }
}

private struct CaptureDropRow: View {
  let number: Int
  let item: CaptureDropList.Item
  let isPinned: Bool
  @Binding var hover: CaptureDropList.Hover?
  let remove: () -> Void

  var body: some View {
    let isHovered = hover?.row == item.id
    let active = isHovered || isPinned
    HStack(spacing: CaptureDropListStyle.rowSpacing) {
      CaptureThumb(item: item)
      Text(item.source ?? CaptureCaption.kind(isVideo: item.video != nil))
        .textStyle(.body).foregroundStyle(.primary).lineLimit(1)
      Spacer(minLength: 0)
      if active {
        Button(action: remove) {
          Image(systemName: "trash").textStyle(.callout).fontWeight(.medium)
            .foregroundStyle(
              isHovered && hover?.isOnTrash == true
                ? AnyShapeStyle(.token(.destructive))
                : AnyShapeStyle(.primary.opacity(CaptureDropListStyle.trash))
            )
            .frame(width: CaptureDropListStyle.trashSize, height: CaptureDropListStyle.trashSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isOn in
          if isOn {
            hover = .init(row: item.id, isOnTrash: true)
          } else if isHovered {
            hover?.isOnTrash = false
          }
        }
        .help("Remove")
      } else if let video = item.video {
        Text(CaptureCaption.length(video))
          .textStyle(.callout).monospacedDigit().foregroundStyle(.secondary).fixedSize()
          .padding(.trailing, Space.xs)
      }
    }
    .padding(.horizontal, CaptureDropListStyle.rowPadding)
    .frame(height: CaptureDropListStyle.rowHeight)
    .background(
      .white.opacity(active ? CaptureDropListStyle.rowHover : 0),
      in: RoundedRectangle(cornerRadius: CaptureDropListStyle.rowRadius, style: .continuous)
    )
    .contentShape(Rectangle())
    .onHover { isOn in
      if isOn != isHovered { hover = isOn ? .init(row: item.id) : nil }
    }
    // The trash is drawn only under the pointer, which VoiceOver and Voice Control do not move.
    .accessibilityRepresentation {
      HStack {
        Text(
          CaptureCaption.accessibilityLabel(
            number: number, source: item.source, isVideo: item.video != nil, missing: false)
        )
        .accessibilityValue(item.video.map(CaptureCaption.length) ?? "")
        Button("Remove capture \(number)", action: remove)
      }
    }
  }
}

private struct CaptureThumb: View {
  let item: CaptureDropList.Item

  var body: some View {
    Group {
      if let image = item.thumbnail {
        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
      } else {
        CaptureThumbPlaceholder(isVideo: item.video != nil)
      }
    }
    .frame(width: CaptureDropListStyle.thumb.width, height: CaptureDropListStyle.thumb.height)
    .clipShape(RoundedRectangle(cornerRadius: CaptureDropListStyle.thumbRadius, style: .continuous))
    .overlay {
      if item.video != nil {
        Image(systemName: "play.fill")
          .font(.system(size: CaptureDropListStyle.playGlyph))
          .fontWeight(.bold)
          .foregroundStyle(Color(nsColor: .white))
          .frame(width: CaptureDropListStyle.playDot, height: CaptureDropListStyle.playDot)
          .background(Circle().fill(Color(nsColor: .black).opacity(CaptureDropListStyle.playFill)))
      }
    }
  }
}
