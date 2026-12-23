import DesignSystem
import SwiftUI

struct GlyphSlot: View {
  let glyph: OverlayGlyph

  var body: some View {
    GlyphView(glyph: glyph)
      .id(glyph)
      .transition(.blurReplace)
  }
}

private struct GlyphView: View {
  let glyph: OverlayGlyph

  var body: some View {
    Group {
      switch glyph {
      case .success:
        symbol("checkmark").fontWeight(.bold).foregroundStyle(.token(.success))
      case .attention:
        symbol("exclamationmark.triangle.fill").foregroundStyle(.token(.attention))
      }
    }
    .frame(width: OverlayMetrics.glyphSize, height: OverlayMetrics.glyphSize)
    .accessibilityHidden(true)
  }

  private func symbol(_ name: String) -> some View {
    Image(systemName: name).textStyle(.overlayGlyph)
  }
}
