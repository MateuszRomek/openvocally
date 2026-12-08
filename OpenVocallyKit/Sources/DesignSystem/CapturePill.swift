#if FEATURE_CAPTURE
  import AppKit
  import SwiftUI

  /// The pill under the notch that says what a dictation will paste besides its text: the last
  /// screenshot and how many there are, or a red dot and the time while a video records. One
  /// line, drawn on the notch's black so it reads as part of it in every appearance.
  public struct CapturePill: View {
    public enum Content: Equatable {
      case screenshots(count: Int, last: NSImage?)
      /// `elapsed` freezes the time for the Design Gallery; nil counts from `since`.
      case recording(since: Date, elapsed: Duration? = nil)
    }

    let content: Content
    private let action: (() -> Void)?
    private let reduceMotionOverride: Bool?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    /// `reduceMotion` forces the Reduce Motion variant on or off; nil follows the system.
    /// `action` is what VoiceOver's press runs, the same as a click on the pill's panel.
    public init(_ content: Content, reduceMotion: Bool? = nil, action: (() -> Void)? = nil) {
      self.content = content
      self.action = action
      reduceMotionOverride = reduceMotion
    }

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    public var body: some View {
      switch content {
      case .screenshots(let count, let last):
        pill(label: count == 1 ? "1 screenshot" : "\(count) screenshots") {
          Thumbnail(image: last)
          Text(count, format: .number)
            .textStyle(.overlayLabel)
            .monospacedDigit()
        }
      case .recording(_, let elapsed?):
        recording(elapsed)
      case .recording(let since, nil):
        TimelineView(.periodic(from: since, by: 1)) { context in
          recording(.seconds(context.date.timeIntervalSince(since)))
        }
      }
    }

    private func recording(_ elapsed: Duration) -> some View {
      let time = elapsed.formatted(.time(pattern: .minuteSecond))
      return pill(label: "Recording video, \(time)") {
        Circle()
          .fill(.token(.recording))
          .frame(width: Space.s.points, height: Space.s.points)
        Text(time)
          .textStyle(.overlayLabel)
          .monospacedDigit()
          .contentTransition(reduceMotion ? .identity : .numericText(countsDown: false))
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
