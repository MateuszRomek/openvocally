import SwiftUI

enum CaptureDropListStyle {
  static let width: CGFloat = 172
  static let rowHeight: CGFloat = 40
  static let maxRows = 4
  static let padding: CGFloat = 6
  static let thumb = CGSize(width: 46, height: 30)
  static let thumbRadius: CGFloat = 7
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
  let items: [CapturePill.Item]
  let hoveredRow: String?
  let reduceMotion: Bool
  let remove: (String) -> Void

  /// `remove` gets the trashed item's id. `hoveredRow` pins a row's hover, for the Design Gallery.
  public init(
    _ items: [CapturePill.Item], hoveredRow: String? = nil, reduceMotion: Bool,
    remove: @escaping (String) -> Void = { _ in }
  ) {
    self.items = items
    self.hoveredRow = hoveredRow
    self.reduceMotion = reduceMotion
    self.remove = remove
  }

  public var body: some View {
    let size = Self.size(rows: items.count)
    ScrollView(.vertical) {
      VStack(spacing: 0) {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          CaptureDropRow(number: index + 1, item: item, isPinned: hoveredRow == item.id) {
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
    .frame(width: size.width, height: size.height)
  }

  /// Up to four rows, then it scrolls.
  public static func size(rows: Int) -> CGSize {
    CGSize(
      width: CaptureDropListStyle.width,
      height: CGFloat(min(rows, CaptureDropListStyle.maxRows)) * CaptureDropListStyle.rowHeight
        + 2 * CaptureDropListStyle.padding)
  }
}

private struct CaptureDropRow: View {
  let number: Int
  let item: CapturePill.Item
  let isPinned: Bool
  let remove: () -> Void
  @State private var isHovered = false
  @State private var isTrashHovered = false

  var body: some View {
    let active = isHovered || isPinned
    HStack(spacing: CaptureDropListStyle.rowSpacing) {
      CaptureThumb(
        item: item, size: CaptureDropListStyle.thumb, radius: CaptureDropListStyle.thumbRadius)
      Text(item.source ?? CaptureCaption.kind(isVideo: item.video != nil))
        .textStyle(.body).foregroundStyle(.primary).lineLimit(1)
      Spacer(minLength: 0)
      if active {
        Button(action: remove) {
          Image(systemName: "trash").textStyle(.callout).fontWeight(.medium)
            .foregroundStyle(
              isTrashHovered
                ? AnyShapeStyle(.token(.destructive))
                : AnyShapeStyle(.primary.opacity(CaptureDropListStyle.trash))
            )
            .frame(width: CaptureDropListStyle.trashSize, height: CaptureDropListStyle.trashSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isTrashHovered = $0 }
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
    .onHover {
      isHovered = $0
      if !$0 { isTrashHovered = false }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      CaptureCaption.accessibilityLabel(
        number: number, source: item.source, isVideo: item.video != nil, missing: false)
    )
    .accessibilityValue(item.video.map(CaptureCaption.length) ?? "")
    .accessibilityAction(named: "Remove", remove)
  }
}
