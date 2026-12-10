#if FEATURE_CAPTURE
  import SwiftUI

  /// The words a capture is shown and read under, for the pill's list, the captures row and
  /// VoiceOver. A capture without a source is a "Screenshot" or a "Recording".
  public enum CaptureCaption {
    /// Below this a tile's caption has no room for a name, so it shows only the number.
    static let nameMinWidth: CGFloat = 80

    static func kind(isVideo: Bool) -> String { isVideo ? "Recording" : "Screenshot" }

    /// A video's length as "0:42", whole seconds.
    public static func length(_ duration: Duration) -> String {
      Duration.seconds(duration.components.seconds).formatted(.time(pattern: .minuteSecond))
    }

    /// A row in the pill's list after "N · ": the source, or "Recording · 0:42" for a video.
    static func detail(source: String?, video: Duration?) -> String {
      guard let video else { return source ?? kind(isVideo: false) }
      return kind(isVideo: true) + " · " + length(video)
    }

    /// A tile's caption: "N · Source", the number alone when the tile is too narrow for a name.
    public static func tile(number: Int, source: String?, isVideo: Bool, width: CGFloat) -> String {
      guard width >= nameMinWidth else { return "\(number)" }
      return "\(number) · \(source ?? kind(isVideo: isVideo))"
    }

    /// What VoiceOver reads for a tile: "Screenshot 2, Xcode, deleted".
    public static func accessibilityLabel(number: Int, source: String?, isVideo: Bool, missing: Bool)
      -> String
    {
      ["\(kind(isVideo: isVideo)) \(number)", source, missing ? "deleted" : nil]
        .compactMap(\.self).joined(separator: ", ")
    }
  }

  /// A capture whose image has not loaded or did not decode: its kind's glyph on a faint fill.
  struct CaptureThumbPlaceholder: View {
    let isVideo: Bool

    var body: some View {
      Image(systemName: isVideo ? "video" : "photo")
        .textStyle(.overlayGlyph)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.primary.opacity(CaptureTileStyle.missingFill))
    }
  }
#endif
