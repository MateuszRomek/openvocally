#if FEATURE_CAPTURE
  import DictationCore
  import Foundation
  import Testing

  @testable import Paste

  struct SavedAttachmentsTests {
    private let folder = URL(filePath: "/captures", directoryHint: .isDirectory)
    private let shot = ScreenCapture(fileName: "a.png", kind: .screenshot, createdAt: 1)
    private let clip = ScreenCapture(fileName: "b.mp4", kind: .video(duration: .seconds(2)), createdAt: 2)

    @Test func everyCaptureOnDiskIsPastedInOrder() {
      let saved = SavedAttachments([shot, clip], in: folder) { _ in true }
      #expect(saved.attachments.map(\.file.lastPathComponent) == ["a.png", "b.mp4"])
      #expect(saved.attachments.map(\.kind) == [.image, .video])
      #expect(saved.missing == 0)
    }

    @Test func aMissingFileIsLeftOut() {
      let saved = SavedAttachments([shot, clip], in: folder) { $0.lastPathComponent != "a.png" }
      #expect(saved.attachments.map(\.file.lastPathComponent) == ["b.mp4"])
      #expect(saved.missing == 1)
    }

    @Test func aNameThatLeavesTheFolderIsLeftOut() {
      let escape = ScreenCapture(fileName: "../outside.png", kind: .screenshot, createdAt: 3)
      let saved = SavedAttachments([escape, shot], in: folder) { _ in true }
      #expect(saved.attachments.map(\.file.lastPathComponent) == ["a.png"])
      #expect(saved.missing == 1)
    }

    @Test func noCapturesLeaveTheTextAlone() {
      let saved = SavedAttachments([], in: folder) { _ in true }
      #expect(saved.attachments.isEmpty)
      #expect(saved.missing == 0)
    }

    @Test func everyFileMissingLeavesTheTextAlone() {
      let saved = SavedAttachments([shot, clip], in: folder) { _ in false }
      #expect(saved.attachments.isEmpty)
      #expect(saved.missing == 2)
    }
  }
#endif
