#if FEATURE_LEARN_FROM_EDITS
  import Foundation
  import Synchronization

  /// The thread that talks to other apps. Accessibility calls back on a run loop, and the field has to be
  /// read inside that call: 40 ms later it may be empty.
  final class FieldThread: SerialExecutor {
    static let name = "com.openvocally.edit-learning"

    private struct State {
      var loop: CFRunLoop?
      var takesWork = true
    }

    private let state = Mutex(State())
    /// For work that comes back after the end, such as a judgement.
    private let late = DispatchQueue(label: "\(FieldThread.name).late")

    init() {
      let started = DispatchSemaphore(value: 0)
      let thread = Thread { [self] in
        // A run loop without a source ends at once.
        RunLoop.current.add(Port(), forMode: .default)
        state.withLock { $0.loop = CFRunLoopGetCurrent() }
        started.signal()
        CFRunLoopRun()
        // What was given just before the end is still done.
        CFRunLoopRunInMode(.defaultMode, 0, false)
      }
      thread.name = Self.name
      thread.qualityOfService = .userInitiated
      thread.start()
      started.wait()
    }

    private var isCurrent: Bool { state.withLock { $0.loop === CFRunLoopGetCurrent() } }

    /// Does `work` at once on this thread, and in order from any other. False after the end, and then it
    /// is not done.
    @discardableResult func perform(_ work: @escaping @Sendable () -> Void) -> Bool {
      if isCurrent {
        work()
        return true
      }
      return add(work)
    }

    private func add(_ work: @escaping @Sendable () -> Void) -> Bool {
      state.withLock { state in
        guard state.takesWork, let loop = state.loop else { return false }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, work)
        CFRunLoopWakeUp(loop)
        return true
      }
    }

    /// Ends the thread after the work that it was given before.
    func end() {
      state.withLock { state in
        state.takesWork = false
        state.loop.map(CFRunLoopStop)
      }
    }

    func enqueue(_ job: consuming ExecutorJob) {
      let job = UnownedJob(job)
      let work: @Sendable () -> Void = { [self] in job.runSynchronously(on: asUnownedSerialExecutor()) }
      if !add(work) { late.async(execute: work) }
    }

    func checkIsolated() {
      precondition(isCurrent, "Not on the thread of EditLearner")
    }
  }
#endif
