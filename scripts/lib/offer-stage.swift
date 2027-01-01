// A small window of another app with a corrected word in it, for the word offer's focus check.
// Usage: offer-stage FILE. Writes its focus, caret, text and the word's place to FILE as JSON.
import AppKit

final class Stage: NSObject, NSApplicationDelegate {
  private let file: URL
  private let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 520, height: 180), styleMask: [.titled, .resizable],
    backing: .buffered, defer: false)
  private let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 520, height: 180))
  private var written = Data()

  init(file: URL) { self.file = file }

  func applicationDidFinishLaunching(_ notification: Notification) {
    window.title = "Offer stage"
    field.font = .systemFont(ofSize: 15)
    field.textContainerInset = NSSize(width: 16, height: 16)
    field.isAutomaticSpellingCorrectionEnabled = false
    field.inlinePredictionType = .no
    field.string = "Wdrażam to na Vercel jutro rano."
    field.setSelectedRange(NSRange(location: 3, length: 0))
    window.contentView = field
    window.center()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(field)
    NSApp.activate(ignoringOtherApps: true)
    Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in self?.report() }
  }

  private func report() {
    let text = field.string as NSString
    let caret = field.selectedRange()
    let word = text.range(of: "Vercel")
    let state: [String: Any] = [
      "pid": Int(getpid()), "isActive": NSApp.isActive,
      "hasKeys": NSApp.isActive && window.isKeyWindow && window.firstResponder === field,
      "caret": caret.location, "text": field.string,
      "word": rect(word.location == NSNotFound ? caret : word), "caretLine": rect(caret),
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: state, options: .sortedKeys), data != written
    else { return }
    written = data
    try? data.write(to: file, options: .atomic)
  }

  /// As `CGRect` decodes it.
  private func rect(_ range: NSRange) -> [[Double]] {
    let rect = field.firstRect(forCharacterRange: range, actualRange: nil)
    return [[rect.minX, rect.minY], [rect.width, rect.height]]
  }
}

guard CommandLine.arguments.count == 2 else {
  print("Usage: offer-stage FILE")
  exit(2)
}
let stage = Stage(file: URL(fileURLWithPath: CommandLine.arguments[1]))
let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.delegate = stage
app.run()
