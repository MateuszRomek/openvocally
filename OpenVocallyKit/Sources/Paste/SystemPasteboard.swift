import AppKit

/// NSPasteboard.general, read and written from the Paster actor.
struct SystemPasteboard: Pasteboard {
  var changeCount: Int { NSPasteboard.general.changeCount }

  func readItems() -> [PasteboardItemSnapshot] {
    (NSPasteboard.general.pasteboardItems ?? []).map { item in
      PasteboardItemSnapshot(
        representations: item.types.compactMap { type in
          item.data(forType: type).map { PasteboardRepresentation(type: type.rawValue, data: $0) }
        })
    }
  }

  func replace(with items: [PasteboardItemSnapshot], currentHostOnly: Bool) -> Int {
    let board = NSPasteboard.general
    if currentHostOnly {
      board.prepareForNewContents(with: .currentHostOnly)
    } else {
      board.clearContents()
    }
    let objects = items.map { snapshot in
      let item = NSPasteboardItem()
      for representation in snapshot.representations {
        item.setData(representation.data, forType: NSPasteboard.PasteboardType(representation.type))
      }
      return item
    }
    if !objects.isEmpty { board.writeObjects(objects) }
    return board.changeCount
  }
}

#if FEATURE_CAPTURE
  import Synchronization

  extension SystemPasteboard {
    func replaceObserved(with snapshot: PasteboardItemSnapshot, reads: PasteboardReads) -> Int {
      let board = NSPasteboard.general
      board.prepareForNewContents(with: .currentHostOnly)
      let item = NSPasteboardItem()
      let lazy = snapshot.representations.filter { !$0.data.isEmpty }
      for marker in snapshot.representations where marker.data.isEmpty {
        item.setData(marker.data, forType: NSPasteboard.PasteboardType(marker.type))
      }
      let provider = LazyItemProvider(representations: lazy, reads: reads)
      item.setDataProvider(provider, forTypes: lazy.map { NSPasteboard.PasteboardType($0.type) })
      LazyItemProvider.live.withLock { $0[ObjectIdentifier(provider)] = provider }
      board.writeObjects([item])
      return board.changeCount
    }
  }

  /// Hands the data over when the target reads it, which is the only cross-app signal that a
  /// paste was consumed.
  private final class LazyItemProvider: NSObject, NSPasteboardItemDataProvider, Sendable {
    static let live = Mutex<[ObjectIdentifier: LazyItemProvider]>([:])

    private let representations: [PasteboardRepresentation]
    private let reads: PasteboardReads

    init(representations: [PasteboardRepresentation], reads: PasteboardReads) {
      self.representations = representations
      self.reads = reads
    }

    func pasteboard(
      _ pasteboard: NSPasteboard?, item: NSPasteboardItem,
      provideDataForType type: NSPasteboard.PasteboardType
    ) {
      guard let representation = representations.first(where: { $0.type == type.rawValue }) else { return }
      item.setData(representation.data, forType: type)
      reads.record(type.rawValue)
    }

    func pasteboardFinishedWithDataProvider(_ pasteboard: NSPasteboard) {
      _ = Self.live.withLock { $0.removeValue(forKey: ObjectIdentifier(self)) }
    }
  }
#endif
