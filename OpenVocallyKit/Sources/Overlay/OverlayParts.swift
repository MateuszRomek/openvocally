import DesignSystem
import SwiftUI

struct AttentionGlyph: View {
  var body: some View {
    Image(systemName: "exclamationmark.triangle.fill")
      .textStyle(.overlayGlyph)
      .foregroundStyle(.token(.attention))
      .frame(width: OverlayMetrics.glyphSize, height: OverlayMetrics.glyphSize)
      .accessibilityHidden(true)
  }
}
