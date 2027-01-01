import SwiftUI

/// A company's logo on a light tile, as large as an app icon that heads a detail. The tile is
/// light in dark mode too, because a logo keeps its own colors and some are black. `width` evens
/// out how large logos of different shapes look. Hidden from VoiceOver, so name the company beside it.
public struct LogoTile: View {
  let logo: Image
  let width: CGFloat

  public init(_ logo: Image, width: CGFloat) {
    self.logo = logo
    self.width = width
  }

  public var body: some View {
    logo
      .resizable()
      .interpolation(.high)
      .scaledToFit()
      .frame(width: width, height: width)
      .frame(width: IconSize.detail.points, height: IconSize.detail.points)
      .background(.token(.logoTile), in: Radius.small.shape)
      .overlay { Radius.small.shape.strokeBorder(.token(.separator), lineWidth: 0.5) }
      .accessibilityHidden(true)
  }
}
