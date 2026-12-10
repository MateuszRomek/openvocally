import AppKit

// `paste-receiver <output file>` stands in for the app a dictation pastes into. It has no
// window and never activates, so it takes no focus and shows nothing on any display. Each
// Cmd+V that reaches its process, such as one posted with `CGEvent.postToPid`, appends one
// JSON line to the output file with what the general pasteboard held at that moment: its
// types, the text, the file URLs and the byte count of each image type.
final class ReceiverApplication: NSApplication {
  var output: URL?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, event.modifierFlags.contains(.command), event.keyCode == 0x09 {
      record()
    }
    super.sendEvent(event)
  }

  private func record() {
    guard let output else { return }
    let pasteboard = NSPasteboard.general
    var line: [String: Any] = ["types": (pasteboard.types ?? []).map(\.rawValue)]
    if let text = pasteboard.string(forType: .string) { line["text"] = text }
    let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    if let urls = urls as? [URL], !urls.isEmpty { line["fileURLs"] = urls.map(\.path) }
    var images: [String: Int] = [:]
    for type in [NSPasteboard.PasteboardType.png, .tiff] {
      if let data = pasteboard.data(forType: type) { images[type.rawValue] = data.count }
    }
    if !images.isEmpty { line["imageBytes"] = images }
    guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
    if !FileManager.default.fileExists(atPath: output.path) {
      FileManager.default.createFile(atPath: output.path, contents: nil)
    }
    guard let handle = try? FileHandle(forWritingTo: output) else { return }
    handle.seekToEndOfFile()
    handle.write(data + Data("\n".utf8))
    try? handle.close()
  }
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 1, let path = arguments.first else {
  FileHandle.standardError.write(Data("Usage: paste-receiver <output file>\n".utf8))
  exit(2)
}
let app = ReceiverApplication.shared as! ReceiverApplication
app.output = URL(filePath: path)
app.setActivationPolicy(.accessory)
app.run()
