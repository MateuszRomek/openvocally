#if FEATURE_CAPTURE
  import AppKit
  import SwiftUI

  /// The pill under the notch that says what a dictation will paste besides its text: the last
  /// screenshot and how many there are. While a video records, `CaptureStopWing` takes its place.
  /// One line, drawn on the notch's black so it reads as part of it in every appearance.
  public struct CapturePill: View {
    public enum Content: Equatable {
      case screenshots(count: Int, last: NSImage?)
    }

    let content: Content
    private let action: (() -> Void)?

    /// `action` is what VoiceOver's press runs, the same as a click on the pill's panel.
    public init(_ content: Content, action: (() -> Void)? = nil) {
      self.content = content
      self.action = action
    }

    public var body: some View {
      switch content {
      case .screenshots(let count, let last):
        pill(label: count == 1 ? "1 screenshot" : "\(count) screenshots") {
          Thumbnail(image: last)
          Text(count, format: .number)
            .textStyle(.overlayLabel)
            .monospacedDigit()
        }
      }
    }

    private func pill(label: String, @ViewBuilder content: () -> some View) -> some View {
      HStack(spacing: Space.xs.points, content: content)
        .padding(.horizontal, Space.s)
        .padding(.vertical, Space.xs)
        .surface(.notch, in: Capsule())
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action?() }
    }
  }

  private struct Thumbnail: View {
    let image: NSImage?

    var body: some View {
      Group {
        if let image {
          Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
          Image(systemName: "photo").textStyle(.overlayGlyph).foregroundStyle(.secondary)
        }
      }
      .frame(width: IconSize.row.points, height: Space.l.points)
      .clipShape(RoundedRectangle(cornerRadius: Space.xs.points, style: .continuous))
    }
  }
#endif
