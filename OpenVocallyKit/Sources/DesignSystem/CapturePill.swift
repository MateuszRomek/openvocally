#if FEATURE_CAPTURE
  import AppKit
  import SwiftUI

  /// The capture pill's values, from the capture polish lab. docs/design.md gives each reason.
  enum CapturePillStyle {
    static let listWidth: CGFloat = 280
    static let rowHeight: CGFloat = 40
    static let maxRows = 5
    static let listPadding: CGFloat = 6
    static let rowPadding: CGFloat = 6
    static let rowSpacing: CGFloat = 10
    static let thumbHeight: CGFloat = 32
    static let thumbSlot: CGFloat = 56
    static let thumbRadius: CGFloat = 4
    static let pillThumb = CGSize(width: 20, height: 16)
    static let pillHeight: CGFloat = 24
    static let radius: CGFloat = 12
    static let playDot = 0.55
    static let playDotScale = 0.6
    static let playGlyphScale = 0.3
    static let playDotMin: CGFloat = 11
    static let playGlyphMin: CGFloat = 6
    static let trashSize: CGFloat = 28
    static let trashHover = 0.16
  }

  /// The pill under the notch that says what a dictation will paste besides its text: the
  /// latest capture's thumbnail and how many captures there are. Hovering springs it open into
  /// the list of captures, each with a trash button that takes it out of the dictation. While a
  /// video records, `CaptureStopWing` takes its place. Drawn on the notch's black so it reads as
  /// part of it in every appearance.
  public struct CapturePill: View {
    /// One capture as the pill shows it.
    public struct Item: Identifiable, Equatable {
      public let id: String
      public let thumbnail: NSImage?
      /// Set for a video: its recorded length.
      public let video: Duration?
      public let source: String?

      public init(id: String, thumbnail: NSImage?, video: Duration? = nil, source: String? = nil) {
        self.id = id
        self.thumbnail = thumbnail
        self.video = video
        self.source = source
      }
    }

    let items: [Item]
    let forcesOpen: Bool
    let forcesTrash: String?
    let reduceMotion: Bool?
    let hoverBinding: Binding<Bool>?
    let remove: (String) -> Void
    let shapeFrame: (CGRect) -> Void
    @State private var localHovering = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    /// `hovering` lets a caller reset the hover when it hides the pill, since a hidden panel
    /// never gets the pointer's exit; without it the pill keeps its own. `remove` gets the trashed
    /// item's id. `forcesOpen` and `forcesTrash` pin a state, for the Design Gallery.
    /// `shapeFrame` reports the drawn shape in the hosting view, so the panel takes clicks only there.
    public init(
      _ items: [Item], forcesOpen: Bool = false, forcesTrash: String? = nil, reduceMotion: Bool? = nil,
      hovering: Binding<Bool>? = nil, remove: @escaping (String) -> Void = { _ in },
      shapeFrame: @escaping (CGRect) -> Void = { _ in }
    ) {
      self.items = items
      self.forcesOpen = forcesOpen
      self.forcesTrash = forcesTrash
      self.reduceMotion = reduceMotion
      self.hoverBinding = hovering
      self.remove = remove
      self.shapeFrame = shapeFrame
    }

    private var hovering: Binding<Bool> { hoverBinding ?? $localHovering }
    private var open: Bool { (hovering.wrappedValue || forcesOpen) && !items.isEmpty }
    private var still: Bool { reduceMotion ?? systemReduceMotion }

    public var body: some View {
      let shape = RoundedRectangle(cornerRadius: CapturePillStyle.radius, style: .continuous)
      ZStack(alignment: .top) {
        if open {
          list.transition(.opacity)
        } else if let last = items.last {
          HStack(spacing: Space.xs.points) {
            CaptureThumb(item: last, size: CapturePillStyle.pillThumb)
            Text(items.count, format: .number)
              .textStyle(.overlayLabel)
              .monospacedDigit()
              .contentTransition(.numericText())
          }
          .padding(.horizontal, Space.s)
          .frame(height: CapturePillStyle.pillHeight)
          .contentShape(shape)
          .transition(.opacity)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(items.count == 1 ? "1 capture" : "\(items.count) captures")
          .accessibilityAddTraits(.isButton)
          .accessibilityHint("Opens the list")
          .accessibilityAction { hovering.wrappedValue.toggle() }
        }
      }
      .surface(.notch, in: shape)
      .clipShape(shape)
      .onHover { hovering.wrappedValue = $0 }
      .accessibilityActions {
        if open && !forcesOpen { Button("Close list") { hovering.wrappedValue = false } }
      }
      .animation(Motion.hoverExpand.resolved(reduceMotion: still), value: open)
      .animation(Motion.collapse.resolved(reduceMotion: still), value: items.map(\.id))
      .onGeometryChange(for: CGRect.self) {
        $0.frame(in: .global)
      } action: {
        shapeFrame($0)
      }
      .environment(\.colorScheme, .dark)
    }

    private var list: some View {
      ScrollView(.vertical) {
        VStack(spacing: 0) {
          ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            CaptureListRow(
              number: index + 1, item: item, forcesTrash: forcesTrash == item.id, still: still
            ) { remove(item.id) }
            .transition(.opacity)
          }
        }
        .padding(CapturePillStyle.listPadding)
      }
      .scrollIndicators(items.count > CapturePillStyle.maxRows ? .automatic : .never)
      .scrollBounceBehavior(.basedOnSize)
      .frame(width: CapturePillStyle.listWidth, height: Self.listHeight(rows: items.count))
    }

    /// The open list's height: up to `maxRows` rows, then it scrolls.
    static func listHeight(rows: Int) -> CGFloat {
      CGFloat(min(rows, CapturePillStyle.maxRows)) * CapturePillStyle.rowHeight
        + CapturePillStyle.listPadding * 2
    }

    /// The open list's size, for a panel that never resizes under the pointer.
    public static func openSize(rows: Int) -> CGSize {
      CGSize(width: CapturePillStyle.listWidth, height: listHeight(rows: rows))
    }
  }

  /// "N · Source", or "N · Recording · 0:42" for a video.
  enum CaptureCaption {
    static func detail(_ item: CapturePill.Item) -> String {
      guard let video = item.video else { return item.source ?? "Screenshot" }
      return "Recording · " + video.formatted(.time(pattern: .minuteSecond))
    }
  }

  private struct CaptureListRow: View {
    let number: Int
    let item: CapturePill.Item
    let forcesTrash: Bool
    let still: Bool
    let remove: () -> Void
    @State private var trashHovering = false

    var body: some View {
      let hot = trashHovering || forcesTrash
      HStack(spacing: CapturePillStyle.rowSpacing) {
        CaptureThumb(item: item, height: CapturePillStyle.thumbHeight, maxWidth: CapturePillStyle.thumbSlot)
          .frame(width: CapturePillStyle.thumbSlot, alignment: .leading)
        (Text("\(number)").foregroundStyle(.primary)
          + Text(" · " + CaptureCaption.detail(item)).foregroundStyle(.secondary))
          .textStyle(.body).lineLimit(1)
        Spacer(minLength: 0)
        Button(action: remove) {
          Image(systemName: "trash").textStyle(.body).fontWeight(.medium)
            .foregroundStyle(hot ? AnyShapeStyle(CaptureBarStyle.redText) : AnyShapeStyle(.secondary))
            .frame(width: CapturePillStyle.trashSize, height: CapturePillStyle.trashSize)
            .background(
              RoundedRectangle(cornerRadius: CaptureBarStyle.itemRadius)
                .fill(CaptureBarStyle.red.opacity(hot ? CapturePillStyle.trashHover : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { trashHovering = $0 }
        .help("Remove")
        .accessibilityLabel("Remove capture \(number)")
      }
      .padding(.horizontal, CapturePillStyle.rowPadding)
      .frame(height: CapturePillStyle.rowHeight)
    }
  }

  /// A capture's thumbnail; a video's poster carries ▶ on a dark dot.
  private struct CaptureThumb: View {
    let item: CapturePill.Item
    var height: CGFloat
    var maxWidth = CGFloat.infinity
    var width: CGFloat?

    init(item: CapturePill.Item, size: CGSize) {
      self.item = item
      height = size.height
      width = size.width
    }

    init(item: CapturePill.Item, height: CGFloat, maxWidth: CGFloat) {
      self.item = item
      self.height = height
      self.maxWidth = maxWidth
    }

    var body: some View {
      let aspect = item.thumbnail.map { $0.size.width / max($0.size.height, 1) } ?? 1
      let dot = max(CapturePillStyle.playDotMin, height * CapturePillStyle.playDotScale)
      Group {
        if let image = item.thumbnail {
          Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
          Image(systemName: item.video == nil ? "photo" : "video").textStyle(.overlayGlyph)
            .foregroundStyle(.secondary)
        }
      }
      .frame(width: width ?? min(height * aspect, maxWidth), height: height)
      .clipShape(RoundedRectangle(cornerRadius: CapturePillStyle.thumbRadius, style: .continuous))
      .overlay {
        if item.video != nil {
          Image(systemName: "play.fill")
            .font(.system(size: max(CapturePillStyle.playGlyphMin, height * CapturePillStyle.playGlyphScale)))
            .fontWeight(.bold)
            .foregroundStyle(Color(nsColor: .white))
            .frame(width: dot, height: dot)
            .background(Circle().fill(Color(nsColor: .black).opacity(CapturePillStyle.playDot)))
        }
      }
    }
  }
#endif
