import Darwin
import Foundation
import Testing

@testable import Transcription

struct MappedFilesTests {
  /// Maps a sparse file of `size` bytes for the length of `body`.
  func withMapping(of size: Int, _ body: (Range<mach_vm_address_t>) throws -> Void) throws {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let file = open(url.path, O_RDWR | O_CREAT, 0o600)
    try #require(file >= 0)
    defer { close(file) }
    try #require(ftruncate(file, off_t(size)) == 0)
    let mapped = try #require(mmap(nil, size, PROT_READ, MAP_SHARED, file, 0))
    try #require(mapped != MAP_FAILED)
    defer { munmap(mapped, size) }
    let start = mach_vm_address_t(UInt(bitPattern: mapped))
    try body(start..<start + mach_vm_size_t(size))
  }

  func residentPages(of range: Range<mach_vm_address_t>) -> Int {
    let page = mach_vm_size_t(getpagesize())
    var pages = [CChar](repeating: 0, count: Int((range.upperBound - range.lowerBound) / page))
    mincore(
      UnsafeMutableRawPointer(bitPattern: UInt(range.lowerBound)),
      Int(range.upperBound - range.lowerBound), &pages)
    return pages.count { $0 & CChar(MINCORE_INCORE) != 0 }
  }

  @Test func `a large mapped file is read into memory`() throws {
    try withMapping(of: Int(MappedFiles.smallest)) { range in
      #expect(MappedFiles.regions().contains(range))
      #expect(residentPages(of: range) == 0)
      #expect(MappedFiles.readAhead() >= MappedFiles.smallest)
      #expect(residentPages(of: range) > 0)
    }
  }

  @Test func `a small mapped file is left alone`() throws {
    try withMapping(of: Int(MappedFiles.smallest) / 2) { range in
      #expect(!MappedFiles.regions().contains { $0.overlaps(range) })
    }
  }
}
