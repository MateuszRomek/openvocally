#if FEATURE_CAPTURE
  import AVFoundation
  import ImageIO

  /// Decodes a capture file down to a thumbnail, off the main actor: a screenshot's pixels or a
  /// video's first frame, at most `maxPixels` on its longer side.
  public enum CaptureThumbnail {
    @concurrent public static func load(file: URL, isVideo: Bool, maxPixels: CGFloat) async -> CGImage? {
      if isVideo {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
        return try? await generator.image(at: .zero).image
      }
      guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixels,
      ]
      return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
  }
#endif
