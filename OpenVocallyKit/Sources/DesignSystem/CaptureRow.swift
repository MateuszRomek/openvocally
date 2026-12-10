#if FEATURE_CAPTURE
  import AppKit
  import SwiftUI

  /// Every literal of `CaptureRow` and `CaptureTile`, as chosen in the captures view lab.
  public enum CaptureTileStyle {
    /// Tall enough that code and text in a screenshot stay recognisable.
    public static let height: CGFloat = 96
    public static let minWidth: CGFloat = 64
    public static let maxWidth: CGFloat = 267
    /// Cuts the last visible tile near its middle in a 9-capture row at the 360 pt pane.
    static let spacing: CGFloat = 14
    /// Wide enough to read as "more this way" rather than a cut.
    static let fade: CGFloat = 48
    /// Below this a caption has no room for a name, so it shows only the number.
    static let captionNameMinWidth: CGFloat = 80
    static let missingAspect: CGFloat = 1.4
    /// A screen's shape, for an image that reports no height.
    static let fallbackAspect: CGFloat = 16 / 10
    static let badgeInset: CGFloat = 6
    static let badgePaddingH: CGFloat = 5
    static let badgePaddingV: CGFloat = 1
    static let badgeFill = 0.55
    static let badgeFillContrast = 0.85
    static let wash = 0.1
    static let lift: CGFloat = 1
    static let shadowOpacity = 0.28
    static let shadowRadius: CGFloat = 6
    static let shadowY: CGFloat = 2
    static let border = 0.12
    static let borderContrast = 0.5
    static let borderWidth: CGFloat = 0.5
    static let borderWidthContrast: CGFloat = 1
    static let ringWidth: CGFloat = 2
    static let ringWidthContrast: CGFloat = 3
    static let ringOutset: CGFloat = 3
    static let missingFill = 0.04
    static let missingGlyph: CGFloat = 16

    /// A tile keeps its image's aspect between the width bounds; a missing file gets a fixed one.
    public static func width(aspect: CGFloat?) -> CGFloat {
      guard let aspect, aspect.isFinite, aspect > 0 else { return height * missingAspect }
      return min(max(height * aspect, minWidth), maxWidth)
    }

    /// "N · Source", the number alone when the tile is too narrow for a name. Without a source a
    /// screenshot reads "Screenshot" and a video "Recording".
    public static func caption(number: Int, source: String?, isVideo: Bool, width: CGFloat) -> String {
      guard width >= captionNameMinWidth else { return "\(number)" }
      let name = source ?? (isVideo ? "Recording" : "Screenshot")
      return "\(number) · \(name)"
    }
  }

  /// Which ends of a horizontal row hide content and get the fade.
  struct CaptureRowEdges: Equatable, Sendable {
    var leading = false
    var trailing = false

    init(leading: Bool = false, trailing: Bool = false) {
      self.leading = leading
      self.trailing = trailing
    }

    init(offset: CGFloat, visibleWidth: CGFloat, contentWidth: CGFloat) {
      leading = offset > 1
      trailing = offset + visibleWidth < contentWidth - 1
    }
  }

  /// A transcript's captures under its text: "Captures · N", then one row in capture order that
  /// bleeds to the pane edges and fades the ends that hide content.
  public struct CaptureRow<Tiles: View>: View {
    let count: Int
    let tiles: Tiles
    @State private var edges = CaptureRowEdges()

    public init(count: Int, @ViewBuilder tiles: () -> Tiles) {
      self.count = count
      self.tiles = tiles()
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: Space.xs.points) {
        Text("Captures · \(count)")
          .textStyle(.subheadline)
          .fontWeight(.medium)
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .padding(.horizontal, Space.l)
        ScrollView(.horizontal) {
          HStack(alignment: .top, spacing: CaptureTileStyle.spacing) { tiles }
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s)
        }
        .scrollIndicators(.never)
        .mask { fadeMask }
        .onScrollGeometryChange(for: CaptureRowEdges.self) { geometry in
          CaptureRowEdges(
            offset: geometry.contentOffset.x, visibleWidth: geometry.containerSize.width,
            contentWidth: geometry.contentSize.width)
        } action: { _, new in
          edges = new
        }
      }
      .padding(.vertical, Space.s)
    }

    /// Fades the scrolled content itself, so the ends blend into whatever is behind the row and
    /// span exactly its height. The content's vertical padding keeps hover shadows inside it.
    private var fadeMask: some View {
      HStack(spacing: 0) {
        LinearGradient(
          colors: [edges.leading ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing
        )
        .frame(width: CaptureTileStyle.fade)
        Color.black
        LinearGradient(
          colors: [.black, edges.trailing ? .clear : .black], startPoint: .leading, endPoint: .trailing
        )
        .frame(width: CaptureTileStyle.fade)
      }
    }
  }

  /// One capture in a `CaptureRow`: the image at `CaptureTileStyle.height` with its caption under
  /// it. Hover lifts it with a shadow and a wash, without moving its neighbours; the keyboard
  /// focus ring shows at once. A missing file is a quiet "File deleted" tile.
  public struct CaptureTile: View {
    public enum Kind: Equatable, Sendable {
      case screenshot
      case video(duration: String)
    }

    let image: NSImage?
    let aspect: CGFloat?
    let kind: Kind
    let number: Int
    let source: String?
    let missing: Bool
    let hovered: Bool?
    let focusRing: Bool?
    let increasedContrast: Bool?
    @State private var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFocused) private var focused

    /// `aspect` sizes the tile before `image` arrives, so the row does not shift as thumbnails
    /// load. `hovered`, `focusRing` and `increasedContrast` force a state for the gallery; nil
    /// follows the pointer, the focus and the system.
    public init(
      image: NSImage?, aspect: CGFloat? = nil, kind: Kind, number: Int, source: String?, missing: Bool,
      hovered: Bool? = nil, focusRing: Bool? = nil, increasedContrast: Bool? = nil
    ) {
      self.image = image
      self.aspect = aspect
      self.kind = kind
      self.number = number
      self.source = source
      self.missing = missing
      self.hovered = hovered
      self.focusRing = focusRing
      self.increasedContrast = increasedContrast
    }

    private var isContrast: Bool { increasedContrast ?? (contrast == .increased) }
    private var lifted: Bool { !missing && (hovered ?? hovering) }
    private var ringed: Bool { focusRing ?? focused }
    private var shape: RoundedRectangle {
      RoundedRectangle(cornerRadius: Radius.small.points, style: .continuous)
    }
    private var width: CGFloat {
      missing
        ? CaptureTileStyle.width(aspect: nil)
        : CaptureTileStyle.width(aspect: aspect ?? image.map(Self.aspect))
    }

    private static func aspect(_ image: NSImage) -> CGFloat {
      image.size.height > 0 ? image.size.width / image.size.height : CaptureTileStyle.fallbackAspect
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: Space.xs.points) {
        tile
        Text(
          CaptureTileStyle.caption(
            number: number, source: source, isVideo: kind != .screenshot, width: width)
        )
        .textStyle(.subheadline)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(width: width, alignment: .leading)
        .accessibilityHidden(true)
      }
    }

    private var tile: some View {
      thumb
        .frame(width: width, height: CaptureTileStyle.height, alignment: .topLeading)
        .clipShape(shape)
        .overlay { shape.fill(.white.opacity(lifted ? CaptureTileStyle.wash : 0)) }
        .overlay {
          shape.strokeBorder(
            .primary.opacity(isContrast ? CaptureTileStyle.borderContrast : CaptureTileStyle.border),
            lineWidth: isContrast ? CaptureTileStyle.borderWidthContrast : CaptureTileStyle.borderWidth)
        }
        .overlay(alignment: .bottomLeading) {
          if case .video(let duration) = kind, !missing {
            badge("▶ \(duration)")
          }
        }
        .shadow(
          color: .black.opacity(lifted ? CaptureTileStyle.shadowOpacity : 0),
          radius: lifted ? CaptureTileStyle.shadowRadius : 0, y: lifted ? CaptureTileStyle.shadowY : 0
        )
        .offset(y: lifted ? -CaptureTileStyle.lift : 0)
        .animation(Motion.lift.resolved(reduceMotion: reduceMotion), value: lifted)
        .overlay {
          RoundedRectangle(
            cornerRadius: Radius.small.points + CaptureTileStyle.ringOutset, style: .continuous
          )
          .strokeBorder(
            Color.accentColor,
            lineWidth: isContrast ? CaptureTileStyle.ringWidthContrast : CaptureTileStyle.ringWidth
          )
          .padding(-CaptureTileStyle.ringOutset)
          .opacity(ringed ? 1 : 0)
        }
        .contentShape(shape)
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var thumb: some View {
      if let image, !missing {
        Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
      } else if missing {
        ZStack {
          shape.fill(.primary.opacity(CaptureTileStyle.missingFill))
          VStack(spacing: Space.xxs.points) {
            Image(systemName: kind == .screenshot ? "photo" : "video.slash")
              .foregroundStyle(.tertiary)
              .frame(height: CaptureTileStyle.missingGlyph)
            Text("File deleted").textStyle(.caption).foregroundStyle(.secondary)
          }
        }
      } else {
        shape.fill(.primary.opacity(CaptureTileStyle.missingFill))
      }
    }

    private func badge(_ text: String) -> some View {
      Text(text)
        .textStyle(.captureBadge)
        .foregroundStyle(.white)
        .padding(.horizontal, CaptureTileStyle.badgePaddingH)
        .padding(.vertical, CaptureTileStyle.badgePaddingV)
        .background(
          .black.opacity(isContrast ? CaptureTileStyle.badgeFillContrast : CaptureTileStyle.badgeFill),
          in: Capsule()
        )
        .padding(CaptureTileStyle.badgeInset)
    }
  }
#endif
