import AppKit
import SwiftUI

/// The native search field at a width of its own. `searchable` gives no say over its width and takes a
/// third of a small window.
struct SearchField: NSViewRepresentable {
  @Binding var text: String
  let prompt: String

  static let width: CGFloat = 190

  func makeNSView(context: Context) -> NSSearchField {
    let field = NSSearchField()
    field.placeholderString = prompt
    field.setAccessibilityLabel(prompt)
    field.delegate = context.coordinator
    return field
  }

  func updateNSView(_ field: NSSearchField, context: Context) {
    context.coordinator.text = $text
    if field.stringValue != text { field.stringValue = text }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSearchField, context: Context) -> CGSize? {
    CGSize(width: Self.width, height: nsView.intrinsicContentSize.height)
  }

  func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

  /// Also hears of the clear button and Escape.
  @MainActor final class Coordinator: NSObject, NSSearchFieldDelegate {
    var text: Binding<String>

    init(text: Binding<String>) { self.text = text }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSSearchField else { return }
      text.wrappedValue = field.stringValue
    }
  }
}
