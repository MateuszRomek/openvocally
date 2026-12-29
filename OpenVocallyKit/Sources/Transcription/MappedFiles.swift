import Darwin

/// Core ML maps a model it runs on the CPU from a compiled file, and macOS drops those pages when
/// memory is short. The next prediction then faults them in a few at a time: 14 s for the 4 GB of
/// Cohere Transcribe 2.0 on an M1 Pro, against 2 s for one request for the whole file.
enum MappedFiles {
  /// Smaller files fault in fast enough.
  static let smallest: mach_vm_size_t = 128 << 20

  /// Asks for the pages of every large file mapped into this process, and returns once they are
  /// read. Returns the bytes covered. Quick when they are in memory already.
  @discardableResult
  static func readAhead() -> mach_vm_size_t {
    var covered: mach_vm_size_t = 0
    for region in regions() {
      guard let start = UnsafeMutableRawPointer(bitPattern: UInt(region.lowerBound)) else { continue }
      // A region unmapped since the walk fails here, which is harmless.
      if madvise(start, Int(region.upperBound - region.lowerBound), MADV_WILLNEED) == 0 {
        covered += region.upperBound - region.lowerBound
      }
    }
    return covered
  }

  static func regions() -> [Range<mach_vm_address_t>] {
    var found: [Range<mach_vm_address_t>] = []
    var address: mach_vm_address_t = 0
    while true {
      var size: mach_vm_size_t = 0
      // Zero keeps the walk out of submaps, such as the shared system libraries.
      var depth: natural_t = 0
      var info = vm_region_submap_info_64()
      var count = mach_msg_type_number_t(
        MemoryLayout<vm_region_submap_info_64>.size / MemoryLayout<natural_t>.size)
      let result = withUnsafeMutablePointer(to: &info) { info in
        info.withMemoryRebound(to: Int32.self, capacity: Int(count)) {
          mach_vm_region_recurse(mach_task_self_, &address, &size, &depth, $0, &count)
        }
      }
      guard result == KERN_SUCCESS else { return found }
      if info.is_submap == 0, info.external_pager != 0, size >= smallest {
        found.append(address..<address + size)
      }
      address += size
    }
  }
}
