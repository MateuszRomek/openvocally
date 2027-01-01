// A window with a text view in an app that, like one built on Chromium, names no focused field until
// AXEnhancedUserInterface is set on it. For scripts/vm/scenarios/learn-edits.sh.
// Usage: sleeping-app FILE. Appends "on" or "off" to FILE each time the attribute is set.
import AppKit

private let attribute = NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface")

final class SleepingApp: NSApplication {
  private var isAwake = false

  override func accessibilityAttributeValue(_ name: NSAccessibility.Attribute) -> Any? {
    if name == attribute { return isAwake }
    if name == .focusedUIElement, !isAwake { return nil }
    return super.accessibilityAttributeValue(name)
  }

  override func accessibilityIsAttributeSettable(_ name: NSAccessibility.Attribute) -> Bool {
    name == attribute || super.accessibilityIsAttributeSettable(name)
  }

  override func accessibilitySetValue(_ value: Any?, forAttribute name: NSAccessibility.Attribute) {
    guard name == attribute else { return super.accessibilitySetValue(value, forAttribute: name) }
    isAwake = value as? Bool == true
    let log = FileHandle(forWritingAtPath: CommandLine.arguments[1])
    log?.seekToEndOfFile()
    log?.write(Data((isAwake ? "on\n" : "off\n").utf8))
  }
}

let app = SleepingApp.shared
app.setActivationPolicy(.regular)
let window = NSWindow(
  contentRect: NSRect(x: 200, y: 300, width: 600, height: 120), styleMask: [.titled], backing: .buffered,
  defer: false)
let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 120))
field.font = .systemFont(ofSize: 20)
field.isAutomaticSpellingCorrectionEnabled = false
window.contentView = field
// Cmd+V is a menu item.
let edit = NSMenu(title: "Edit")
edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
let menu = NSMenu()
for submenu in [NSMenu(title: "App"), edit] {
  menu.addItem(withTitle: submenu.title, action: nil, keyEquivalent: "").submenu = submenu
}
app.mainMenu = menu
window.makeKeyAndOrderFront(nil)
window.makeFirstResponder(field)
app.activate(ignoringOtherApps: true)
app.run()
