import AppKit

enum CaptureKind { case image, video }

struct Capture: Identifiable {
  let id: Int
  let kind: CaptureKind
  let name: String
  let file: URL
  /// Nil when the file is gone.
  let image: NSImage?
  let bytes: Int64
  var duration: String?

  var missing: Bool { image == nil }
  var aspect: CGFloat { image.map { $0.size.width / $0.size.height } ?? 1.4 }
  var detail: String {
    if missing { return "Deleted" }
    return duration ?? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
  }
}

enum DemoState: String, CaseIterable, Identifiable {
  case one, three, nine, video, missing
  var id: Self { self }
  var label: String {
    switch self {
    case .one: "1 item"
    case .three: "3 items"
    case .nine: "9 items"
    case .video: "Video only"
    case .missing: "Missing files"
    }
  }
}

/// Fake app screenshots drawn once and written as PNGs, so drag-out and Open get a real file.
enum Library {
  enum Scene: CaseIterable {
    case editor, browser, chat, recording, terminal, settings, sheet, calendar, mail
  }

  static let folder: URL = {
    let url = FileManager.default.temporaryDirectory.appending(path: "CapturesViewLab")
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }()

  private static var cache: [Scene: Capture] = [:]

  static func items(_ state: DemoState) -> [Capture] {
    let scenes: [Scene] =
      switch state {
      case .one: [.editor]
      case .three: [.editor, .chat, .recording]
      case .nine: [.editor, .browser, .chat, .recording, .terminal, .settings, .sheet, .calendar, .mail]
      case .video: [.recording]
      case .missing: [.editor, .browser, .recording]
      }
    return scenes.enumerated().map { index, scene in
      let item = capture(scene)
      if state == .missing && index > 0 {
        return Capture(
          id: index, kind: item.kind, name: item.name,
          file: folder.appending(path: "deleted-\(index).png"), image: nil, bytes: 0,
          duration: nil)
      }
      return Capture(
        id: index, kind: item.kind, name: item.name, file: item.file, image: item.image,
        bytes: item.bytes, duration: item.duration)
    }
  }

  static func capture(_ scene: Scene) -> Capture {
    if let hit = cache[scene] { return hit }
    let (name, size, bytes, draw) = spec(scene)
    let image = render(size, draw)
    let file = folder.appending(path: "\(name).png")
    if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    {
      try? data.write(to: file)
    }
    let made = Capture(
      id: 0, kind: scene == .recording ? .video : .image, name: name, file: file, image: image,
      bytes: bytes, duration: scene == .recording ? "0:42" : nil)
    cache[scene] = made
    return made
  }

  private static func spec(_ scene: Scene) -> (String, CGSize, Int64, (Painter) -> Void) {
    switch scene {
    case .editor: ("Code editor", CGSize(width: 1440, height: 900), 1_420_000, editor)
    case .browser: ("Staging page", CGSize(width: 1200, height: 900), 980_000, browser)
    case .chat: ("Chat thread", CGSize(width: 720, height: 1280), 620_000, chat)
    case .recording: ("Screen recording", CGSize(width: 1280, height: 800), 8_400_000, design)
    case .terminal: ("Terminal", CGSize(width: 1800, height: 420), 410_000, terminal)
    case .settings: ("Settings", CGSize(width: 1000, height: 800), 540_000, settings)
    case .sheet: ("Spreadsheet", CGSize(width: 1400, height: 900), 1_100_000, sheet)
    case .calendar: ("Calendar", CGSize(width: 1100, height: 800), 720_000, calendar)
    case .mail: ("Mail", CGSize(width: 1200, height: 800), 860_000, mail)
    }
  }

  private static func render(_ size: CGSize, _ draw: (Painter) -> Void) -> NSImage {
    let ctx = CGContext(
      data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: size.height)
    ctx.scaleBy(x: 1, y: -1)
    draw(Painter(ctx: ctx, size: size))
    return NSImage(cgImage: ctx.makeImage()!, size: size)
  }

  // MARK: Scenes

  private static let syntax: [UInt32] = [0xC678DD, 0x61AFEF, 0x98C379, 0xE5C07B, 0xABB2BF, 0xE06C75]

  private static func editor(_ p: Painter) {
    var r = Rand(seed: 3)
    p.rect(0, 0, 1440, 900, 0x1E1F24)
    p.titlebar(0x2A2B31, height: 52)
    p.rect(0, 52, 260, 848, 0x232429)
    for i in 0..<16 { p.rect(28 + (i % 4 == 0 ? 0 : 18), 84 + CGFloat(i) * 34, 60 + r.next() * 130, 12, 0x5A5D66, r: 4) }
    p.rect(260, 52, 1180, 40, 0x26272C)
    p.rect(260, 52, 190, 40, 0x1E1F24)
    p.rect(280, 66, 120, 12, 0x8A8D96, r: 4)
    p.rect(450, 66, 110, 12, 0x4A4C55, r: 4)
    p.rect(260, 110 + 7 * 30 - 8, 1180, 28, 0x2C2E36)
    for i in 0..<25 {
      let y = 110 + CGFloat(i) * 30
      p.rect(284, y, 22, 12, 0x4A4C55, r: 3)
      var x = 340 + CGFloat(Int(r.next() * 4)) * 34
      for _ in 0..<(1 + Int(r.next() * 4)) {
        let w = 30 + r.next() * 150
        p.rect(x, y, w, 12, syntax[Int(r.next() * 6) % 6], r: 3)
        x += w + 12
      }
    }
    p.rect(1150, 160, 260, 120, 0x2F3138, r: 10)
    p.rect(1170, 180, 160, 12, 0xE06C75, r: 4)
    p.rect(1170, 206, 210, 10, 0x8A8D96, r: 4)
    p.rect(1170, 228, 180, 10, 0x8A8D96, r: 4)
  }

  private static func browser(_ p: Painter) {
    var r = Rand(seed: 7)
    p.rect(0, 0, 1200, 900, 0xFFFFFF)
    p.titlebar(0xE9E9ED, height: 76)
    p.rect(300, 22, 600, 32, 0xFFFFFF, r: 16)
    p.rect(330, 34, 230, 8, 0xB0B0B8, r: 4)
    p.rect(40, 100, 120, 26, 0x1D1D1F, r: 6)
    for i in 0..<4 { p.rect(700 + CGFloat(i) * 110, 108, 80, 10, 0x6E6E73, r: 4) }
    p.rect(40, 160, 1120, 300, 0x3B6CF6, r: 18)
    p.rect(90, 230, 540, 38, 0xFFFFFF, r: 8)
    p.rect(90, 288, 400, 18, 0xFFFFFF, r: 6, a: 0.7)
    p.rect(90, 316, 330, 18, 0xFFFFFF, r: 6, a: 0.7)
    p.rect(90, 368, 170, 50, 0xFFFFFF, r: 25)
    p.rect(760, 200, 340, 220, 0x2A55D6, r: 14)
    let tints: [UInt32] = [0xFDE68A, 0xA7F3D0, 0xFBCFE8]
    for i in 0..<3 {
      let x = 40 + CGFloat(i) * 380
      p.rect(x, 490, 360, 380, 0xF4F5F7, r: 16)
      p.rect(x + 20, 510, 320, 170, tints[i], r: 10)
      p.rect(x + 20, 704, 200 + r.next() * 100, 16, 0x1D1D1F, r: 5)
      p.rect(x + 20, 734, 280, 10, 0x8E8E93, r: 4)
      p.rect(x + 20, 754, 240, 10, 0x8E8E93, r: 4)
    }
  }

  private static func chat(_ p: Painter) {
    var r = Rand(seed: 11)
    p.rect(0, 0, 720, 1280, 0xF2F2F7)
    p.rect(0, 0, 720, 120, 0xFFFFFF)
    p.rect(330, 22, 60, 60, 0x34C759, r: 30)
    p.rect(300, 92, 120, 12, 0x3A3A3C, r: 5)
    var y: CGFloat = 150
    for i in 0..<14 {
      let mine = i % 3 == 1
      let w = 220 + r.next() * 260
      let h: CGFloat = r.next() > 0.6 ? 96 : 56
      let x = mine ? 720 - 24 - w : 24
      if y + h > 1150 { break }
      p.rect(x, y, w, h, mine ? 0x0A84FF : 0xFFFFFF, r: 22)
      p.rect(x + 18, y + 22, w - 60, 10, mine ? 0xFFFFFF : 0x8E8E93, r: 5, a: mine ? 0.85 : 1)
      if h > 60 { p.rect(x + 18, y + 44, w - 110, 10, mine ? 0xFFFFFF : 0x8E8E93, r: 5, a: mine ? 0.85 : 1) }
      y += h + 14
    }
    p.rect(20, 1186, 680, 64, 0xFFFFFF, r: 32)
    p.rect(44, 1212, 200, 12, 0xC7C7CC, r: 5)
  }

  private static func design(_ p: Painter) {
    p.rect(0, 0, 1280, 800, 0x2C2C2C)
    p.titlebar(0x1E1E1E, height: 44)
    p.rect(0, 44, 240, 756, 0x1E1E1E)
    p.rect(1020, 44, 260, 756, 0x1E1E1E)
    for i in 0..<12 { p.rect(20, 70 + CGFloat(i) * 30, 120 + CGFloat(i % 3) * 30, 10, 0x6A6A6A, r: 4) }
    for i in 0..<9 { p.rect(1040, 70 + CGFloat(i) * 44, 220, 28, 0x2C2C2C, r: 6) }
    p.rect(420, 100, 440, 620, 0xFFFFFF, r: 14)
    p.rect(420, 100, 440, 200, 0xFF6B6B, r: 14)
    p.rect(450, 330, 300, 24, 0x1D1D1F, r: 6)
    p.rect(450, 370, 380, 12, 0x8E8E93, r: 5)
    p.rect(450, 392, 340, 12, 0x8E8E93, r: 5)
    for i in 0..<2 { p.rect(450 + CGFloat(i) * 196, 430, 184, 150, [0xFFD166, 0x06D6A0][i], r: 12) }
    p.rect(450, 620, 380, 56, 0x1D1D1F, r: 28)
    p.stroke(444, 424, 392, 162, 0x0D99FF, width: 3)
  }

  private static func terminal(_ p: Painter) {
    var r = Rand(seed: 5)
    p.rect(0, 0, 1800, 420, 0x0C0C0C)
    p.titlebar(0x1C1C1C, height: 36)
    for i in 0..<9 {
      let y = 56 + CGFloat(i) * 38
      if i % 3 == 0 { p.rect(24, y, 16, 14, 0x32D74B, r: 3) }
      var x: CGFloat = i % 3 == 0 ? 56 : 24
      for _ in 0..<(2 + Int(r.next() * 6)) {
        let w = 40 + r.next() * 220
        if x + w > 1760 { break }
        let color: UInt32 = r.next() > 0.8 ? 0x64D2FF : (r.next() > 0.85 ? 0xFFD60A : 0xD0D0D0)
        p.rect(x, y, w, 14, color, r: 3)
        x += w + 14
      }
    }
  }

  private static func settings(_ p: Painter) {
    let icons: [UInt32] = [0x0A84FF, 0xFF9F0A, 0x30D158, 0xFF375F, 0x8E8E93, 0x5E5CE6]
    p.rect(0, 0, 1000, 800, 0xECECEC)
    p.titlebar(0xE2E2E6, height: 52)
    p.rect(0, 52, 260, 748, 0xE2E2E6)
    for i in 0..<12 {
      p.rect(20, 76 + CGFloat(i) * 40, 22, 22, icons[i % 6], r: 6)
      p.rect(54, 82 + CGFloat(i) * 40, 110 + CGFloat(i % 4) * 18, 10, 0x6E6E73, r: 4)
    }
    p.rect(20, 194, 220, 34, 0x0A84FF, r: 8, a: 0.18)
    for g in 0..<3 {
      let top = 90 + CGFloat(g) * 230
      p.rect(300, top, 660, 200, 0xFFFFFF, r: 12)
      for row in 0..<4 {
        let y = top + 22 + CGFloat(row) * 46
        p.rect(324, y + 6, 180 + CGFloat((row + g) % 3) * 40, 12, 0x3A3A3C, r: 5)
        p.rect(880, y, 52, 28, (row + g) % 2 == 0 ? 0x34C759 : 0xD1D1D6, r: 14)
        p.rect((row + g) % 2 == 0 ? 906 : 882, y + 2, 24, 24, 0xFFFFFF, r: 12)
      }
    }
  }

  private static func sheet(_ p: Painter) {
    var r = Rand(seed: 13)
    p.rect(0, 0, 1400, 900, 0xFFFFFF)
    p.titlebar(0xF1F3F4, height: 60)
    p.rect(0, 60, 1400, 44, 0xF8F9FA)
    p.rect(360, 104, 160, 796, 0xD6E8FF)
    for c in 0..<12 { p.rect(40 + CGFloat(c) * 160, 104, 1, 796, 0xE0E0E0) }
    for row in 0..<22 {
      let y = 104 + CGFloat(row) * 36
      p.rect(0, y, 1400, 1, 0xE0E0E0)
      for c in 0..<8 where r.next() > 0.25 {
        p.rect(52 + CGFloat(c) * 160, y + 13, 40 + r.next() * 90, 10, row == 0 ? 0x202124 : 0x5F6368, r: 3)
      }
    }
    p.rect(1000, 460, 360, 380, 0xFFFFFF, r: 8)
    p.stroke(1000, 460, 360, 380, 0xDADCE0, width: 2)
    for b in 0..<6 {
      let h = 60 + r.next() * 240
      p.rect(1030 + CGFloat(b) * 54, 810 - h, 36, h, 0x1A73E8, r: 4)
    }
  }

  private static func calendar(_ p: Painter) {
    let events: [UInt32] = [0xFF9F0A, 0x0A84FF, 0x30D158, 0xBF5AF2]
    var r = Rand(seed: 17)
    p.rect(0, 0, 1100, 800, 0xFFFFFF)
    p.titlebar(0xF5F5F7, height: 60)
    p.rect(30, 80, 220, 26, 0x1D1D1F, r: 6)
    for c in 0...7 { p.rect(30 + CGFloat(c) * 148, 130, 1, 650, 0xE5E5EA) }
    for row in 0...5 { p.rect(30, 130 + CGFloat(row) * 130, 1036, 1, 0xE5E5EA) }
    for row in 0..<5 {
      for c in 0..<7 {
        let x = 36 + CGFloat(c) * 148
        let y = 136 + CGFloat(row) * 130
        p.rect(x + 110, y + 4, 24, 12, 0x8E8E93, r: 4)
        if r.next() > 0.45 { p.rect(x, y + 30, 134, 26, events[Int(r.next() * 4) % 4], r: 6, a: 0.85) }
        if r.next() > 0.7 { p.rect(x, y + 62, 134, 26, events[Int(r.next() * 4) % 4], r: 6, a: 0.85) }
      }
    }
  }

  private static func mail(_ p: Painter) {
    var r = Rand(seed: 19)
    p.rect(0, 0, 1200, 800, 0xFFFFFF)
    p.titlebar(0xF0F0F3, height: 52)
    p.rect(0, 52, 220, 748, 0xF0F0F3)
    for i in 0..<9 { p.rect(24, 80 + CGFloat(i) * 34, 90 + r.next() * 80, 11, 0x6E6E73, r: 4) }
    p.rect(220, 52, 1, 748, 0xD1D1D6)
    for i in 0..<9 {
      let y = 52 + CGFloat(i) * 82
      if i == 1 { p.rect(228, y + 6, 344, 70, 0x0A84FF, r: 8) }
      let ink: UInt32 = i == 1 ? 0xFFFFFF : 0x1D1D1F
      p.rect(248, y + 18, 120 + r.next() * 80, 12, ink, r: 4)
      p.rect(248, y + 40, 260 + r.next() * 40, 9, i == 1 ? 0xFFFFFF : 0x8E8E93, r: 4, a: i == 1 ? 0.8 : 1)
    }
    p.rect(580, 52, 1, 748, 0xD1D1D6)
    p.rect(620, 90, 360, 20, 0x1D1D1F, r: 6)
    p.rect(620, 124, 220, 11, 0x8E8E93, r: 4)
    for i in 0..<12 { p.rect(620, 180 + CGFloat(i) * 26, 480 + (i % 4 == 3 ? -200 : r.next() * 60), 10, 0x3A3A3C, r: 4) }
  }
}

struct Painter {
  let ctx: CGContext
  let size: CGSize

  func rect(
    _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ hex: UInt32, r: CGFloat = 0,
    a: CGFloat = 1
  ) {
    let corner = min(r, w / 2, h / 2)
    ctx.setFillColor(Self.color(hex, a))
    ctx.addPath(
      CGPath(
        roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: corner,
        cornerHeight: corner, transform: nil))
    ctx.fillPath()
  }

  func stroke(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ hex: UInt32, width: CGFloat) {
    ctx.setStrokeColor(Self.color(hex, 1))
    ctx.setLineWidth(width)
    ctx.stroke(CGRect(x: x, y: y, width: w, height: h))
  }

  func titlebar(_ hex: UInt32, height: CGFloat) {
    rect(0, 0, size.width, height, hex)
    let lights: [UInt32] = [0xFF5F57, 0xFEBC2E, 0x28C840]
    for (i, light) in lights.enumerated() {
      rect(20 + CGFloat(i) * 22, height / 2 - 7, 14, 14, light, r: 7)
    }
  }

  static func color(_ hex: UInt32, _ alpha: CGFloat) -> CGColor {
    CGColor(
      srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
  }
}

struct Rand {
  var seed: UInt64
  mutating func next() -> CGFloat {
    seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return CGFloat((seed >> 33) % 1000) / 1000
  }
}
