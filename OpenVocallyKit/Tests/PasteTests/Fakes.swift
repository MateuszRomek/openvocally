import DictationCore
import Foundation
import Synchronization

@testable import Paste

final class FakePasteboard: Pasteboard {
  struct Write: Equatable {
    let items: [PasteboardItemSnapshot]
    let currentHostOnly: Bool
  }

  private struct State {
    var items: [PasteboardItemSnapshot]
    var changeCount = 1
    var writes: [Write] = []
    var reads: PasteboardReads?
  }

  private let state: Mutex<State>
  private let onReadItems: @Sendable () -> Void

  init(items: [PasteboardItemSnapshot], onReadItems: @escaping @Sendable () -> Void = {}) {
    state = Mutex(State(items: items))
    self.onReadItems = onReadItems
  }

  var items: [PasteboardItemSnapshot] { state.withLock { $0.items } }
  var writes: [Write] { state.withLock { $0.writes } }
  var changeCount: Int { state.withLock { $0.changeCount } }

  func readItems() -> [PasteboardItemSnapshot] {
    onReadItems()
    return items
  }

  func replace(with items: [PasteboardItemSnapshot], currentHostOnly: Bool) -> Int {
    state.withLock {
      $0.items = items
      $0.changeCount += 1
      $0.writes.append(Write(items: items, currentHostOnly: currentHostOnly))
      return $0.changeCount
    }
  }

  func replaceObserved(with item: PasteboardItemSnapshot, reads: PasteboardReads) -> Int {
    state.withLock { $0.reads = reads }
    return replace(with: [item], currentHostOnly: true)
  }

  /// The target app reads the types of the item on the board.
  func targetReads(only types: Set<String>? = nil) {
    guard let reads = state.withLock({ $0.reads }) else { return }
    for representation in items.first?.representations ?? []
    where !representation.data.isEmpty && types?.contains(representation.type) != false {
      reads.record(representation.type)
    }
  }

  func userCopies(_ text: String) {
    state.withLock {
      $0.items = [item((PasteboardMarker.plainText, text))]
      $0.changeCount += 1
    }
  }
}

final class FakeKeystroke: PasteKeystroke {
  private let results: Mutex<[Bool]>
  private let posted = Mutex(0)
  private let onPost: @Sendable () -> Void

  init(results: [Bool], onPost: @escaping @Sendable () -> Void = {}) {
    self.results = Mutex(results)
    self.onPost = onPost
  }

  var attempts: Int { posted.withLock { $0 } }

  func postCommandV() async -> HostTime? {
    posted.withLock { $0 += 1 }
    let succeeded = results.withLock { $0.isEmpty ? true : $0.removeFirst() }
    if succeeded { onPost() }
    return succeeded ? HostTime(ticks: 42) : nil
  }
}

final class SleepLog: Sendable {
  private let durations = Mutex<[Duration]>([])
  private let start = ContinuousClock.now
  private let elapsedTime = Mutex(Duration.zero)
  /// How much longer than asked each `instant` sleep takes on the fake clock, as under load.
  private let stretch: Int
  var recorded: [Duration] { durations.withLock { $0 } }
  var elapsed: Duration { elapsedTime.withLock { $0 } }

  init(stretch: Int = 1) { self.stretch = stretch }

  /// The fake clock: moves only when `instant` sleeps.
  @Sendable func now() -> ContinuousClock.Instant { start + elapsed }

  func sleep(_ duration: Duration) async {
    durations.withLock { $0.append(duration) }
    // Blocks the read wait and the long timers, so a scheduled restore stays pending.
    if duration > .milliseconds(300) || duration == Paster.readTick {
      try? await Task.sleep(for: .seconds(3600))
    }
  }

  func instant(_ duration: Duration) async {
    durations.withLock { $0.append(duration) }
    elapsedTime.withLock { $0 += duration * stretch }
  }
}

func item(_ representations: (String, String)...) -> PasteboardItemSnapshot {
  PasteboardItemSnapshot(
    representations: representations.map { PasteboardRepresentation(type: $0.0, data: Data($0.1.utf8)) })
}
