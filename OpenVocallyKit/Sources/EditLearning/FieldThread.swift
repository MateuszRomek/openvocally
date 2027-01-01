#if FEATURE_LEARN_FROM_EDITS
  import Foundation
  import Synchronization

  /// The thread that talks to other apps. Accessibility calls back on a run loop, and the field has to be
  /// read inside that call: 40 ms later it may be empty.
  ///
  /// Everything given to it runs here and in order, until its owner calls `end` in `deinit`. Work holds the
  /// owner, so none can come later.
  final class FieldThread: SerialExecutor {
    static let name = "com.openvocally.edit-learning"

    private let loop = Mutex<CFRunLoop?>(nil)

    init() {
      let started = DispatchSemaphore(value: 0)
      let thread = Thread { [self] in
        // A run loop without a source ends at once.
        RunLoop.current.add(Port(), forMode: .default)
        loop.withLock { $0 = CFRunLoopGetCurrent() }
        started.signal()
        CFRunLoopRun()
      }
      thread.name = Self.name
      thread.qualityOfService = .userInitiated
      thread.start()
      started.wait()
    }

    private var isCurrent: Bool { loop.withLock { $0 === CFRunLoopGetCurrent() } }

    /// Does `work` at once on this thread, and in order from any other.
    func perform(_ work: @escaping @Sendable () -> Void) {
      if isCurrent { work() } else { add(work) }
    }

    /// Ends the thread after the work that it was given before.
    func end() {
      add { CFRunLoopStop(CFRunLoopGetCurrent()) }
    }

    private func add(_ work: @escaping @Sendable () -> Void) {
      loop.withLock { loop in
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(loop)
      }
    }

    func enqueue(_ job: consuming ExecutorJob) {
      let job = UnownedJob(job)
      add { [self] in job.runSynchronously(on: asUnownedSerialExecutor()) }
    }

    func checkIsolated() {
      precondition(isCurrent)
    }
  }
#endif
