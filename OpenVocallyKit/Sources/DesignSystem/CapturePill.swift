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
    private let reduceMotionOverride: Bool?
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    /// `reduceMotion` forces the Reduce Motion variant on or off; nil follows the system.
    public init(_ content: Content, reduceMotion: Bool? = nil) {
      self.content = content
      reduceMotionOverride = reduceMotion
    }

    private var reduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    public var body: some View {
      HStack(spacing: Space.xs.points) {
        switch content {
        case .screenshots(let count, let last):
          Thumbnail(image: last)
          Text(count, format: .number)
            .textStyle(.overlayLabel)
            .monospacedDigit()
        case .recording(let since, let elapsed):
          Circle()
            .fill(.token(.recording))
            .frame(width: Space.s.points, height: Space.s.points)
          if let elapsed {
            Clock(elapsed: elapsed, reduceMotion: reduceMotion)
          } else {
            TimelineView(.periodic(from: since, by: 1)) { context in
              Clock(elapsed: .seconds(context.date.timeIntervalSince(since)), reduceMotion: reduceMotion)
            }
          }
        }
      }
      .padding(.horizontal, Space.s)
      .padding(.vertical, Space.xs)
      .surface(.notch, in: Capsule())
      .environment(\.colorScheme, .dark)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(accessibilityLabel)
      .accessibilityAddTraits(.isButton)
    }

    private var accessibilityLabel: String {
      switch content {
      case .screenshots(let count, _): count == 1 ? "1 screenshot" : "\(count) screenshots"
      case .recording: "Recording video"
      }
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

  private struct Clock: View {
    let elapsed: Duration
    let reduceMotion: Bool

    var body: some View {
      Text(elapsed.formatted(.time(pattern: .minuteSecond)))
        .textStyle(.overlayLabel)
        .monospacedDigit()
        .contentTransition(reduceMotion ? .identity : .numericText(countsDown: false))
    }
  }
#endif
