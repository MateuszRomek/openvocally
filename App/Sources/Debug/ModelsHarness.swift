import SwiftUI

#if DEBUG
  import AppKit
  import Models
  import ObjectiveC
  import Synchronization
  import Transcription

  /// `scripts/models/page-shots.sh`. Launch with `-modelsHarness DIR -dataFolder DIR` to walk the
  /// Models page through its states. Every model is a stand-in in DIR: nothing is downloaded, loaded or
  /// deleted, and the stored active model stays as it is. It clicks and captures as
  /// `VocabularyHarness` does, so the user's mouse, keyboard and focus stay alone.
  @MainActor enum ModelsHarness {
    /// What `AppModel` uses instead of its own models.
    struct Fixture {
      let provisioner: Provisioner
      let runtime: TranscriptionRuntime
      let preferences: ModelPreferences
    }

    static var isRequested: Bool { folder != nil }
    /// Where each `harnessTarget` is, from the top left of its window's content.
    static var targets: [String: CGRect] = [:]

    private static let suite = "com.openvocally.app.debug.models-harness"
    private static let world = World()

    private static var folder: URL? {
      UserDefaults.standard.string(forKey: "modelsHarness").map {
        URL(filePath: $0, directoryHint: .isDirectory)
      }
    }

    static func fixture() -> Fixture? {
      guard let folder, let defaults = UserDefaults(suiteName: suite) else { return nil }
      defaults.removePersistentDomain(forName: suite)
      defaults.set(ModelID.parakeetUltra.rawValue, forKey: "transcription.modelID")
      defaults.set("pl_PL", forKey: "transcription.locale.\(ModelID.appleDictation.rawValue)")
      let models = ModelFolder(root: folder.appending(path: "models", directoryHint: .isDirectory))
      for model in [ModelID.parakeetV3, .parakeetUltra] {
        if case .hosted(let hosted) = model.provider { try? models.writeStandIn(for: hosted) }
      }
      let world = world
      return Fixture(
        provisioner: Provisioner(folder: models, fetcher: world, system: world),
        runtime: TranscriptionRuntime { (model) throws(TranscriptionError) in try await world.load(model) },
        preferences: ModelPreferences(defaults: defaults))
    }

    static func run(_ model: AppModel) async {
      guard let folder else { return }
      // macOS remembers the size this walk gives the window, and the user's Dev app must not open in it.
      let layout = UserDefaults.standard.dictionaryRepresentation().filter {
        $0.key.hasPrefix("NS") && $0.key.contains(" main")
      }
      let appearance = NSApplication.shared.appearance
      let stored = ModelPreferences(defaults: .standard).active
      await model.models.start()
      model.screen = .models
      if let window = await TranscriptsHarness.mainWindow(model) {
        VocabularyHarness.find(NSSplitView.self, in: window) { _ in true }?.autosaveName = nil
        VocabularyHarness.looksActive(window)
        window.setContentSize(NSSize(width: 900, height: 840))
        await walk(model.models, window, folder)
        window.close()
      } else {
        VocabularyHarness.checks.append("FAIL no window")
      }
      NSApplication.shared.appearance = appearance
      check("the stored active model is the same", ModelPreferences(defaults: .standard).active == stored)
      UserDefaults.standard.removePersistentDomain(forName: suite)
      try? (VocabularyHarness.checks.joined(separator: "\n") + "\n").write(
        to: folder.appending(path: "checks.txt"), atomically: true, encoding: .utf8)
      for (setting, frame) in layout { UserDefaults.standard.set(frame, forKey: setting) }
      NSApplication.shared.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }

    private static func walk(_ library: ModelLibrary, _ window: NSWindow, _ folder: URL) async {
      func shot(_ name: String) async { await VocabularyHarness.shot(name, window, folder) }

      check("the active model is ready", await VocabularyHarness.wait { library.runtime == .ready })
      await shot("page")
      let texts = ModelID.allCases.map { model in
        (targets["summary-\(model.rawValue)"]?.minX, targets["languages-text-\(model.name)"]?.minX)
      }
      check(
        "the languages start at the left edge of the summary",
        texts.allSatisfy { summary, languages in
          guard let summary, let languages else { return false }
          return abs(summary - languages) < 0.6
        })
      await hover("languages-\(ModelID.parakeetV3.rawValue)", in: window)
      await shot("hover")
      pointsTo(nil, in: window)
      await languages(.parakeetV3, "languages", window, folder)
      await languages(.whisperTurbo, "languages-long", window, folder)
      await speeds(window, folder)

      library.install(.cohereNano)
      await VocabularyHarness.settle()
      check("a download stays in its section", library.models(in: .available).contains(.cohereNano))
      await shot("downloading")
      await narrow(window) { await shot("narrow-downloading") }
      library.cancelInstall()
      check("Cancel ends it", await VocabularyHarness.wait { !library.isInstalling })

      world.set(.offline)
      library.install(.cohereNano)
      check(
        "a failed download says why",
        await VocabularyHarness.wait { library.state(of: .cohereNano).failure == .download(.offline) })
      await shot("failed")
      await narrow(window) { await shot("narrow-failed") }

      world.set(.slowLoad)
      library.select(.parakeetV3)
      try? await Task.sleep(for: .seconds(2.5))
      check("the new active model loads", library.runtime == .loading)
      await shot("loading")
      world.set(.brokenLoad)
      check("a load that fails is offered again", await VocabularyHarness.wait { library.runtime == .failed })
      await shot("load-failed")
      await narrow(window) { await shot("narrow-load-failed") }

      let row = targets["languages-\(ModelID.appleSpeech.rawValue)"]?.minY
      library.install(.appleSpeech)
      check(
        "an installed model moves to this Mac",
        await VocabularyHarness.wait { library.models(in: .onThisMac).contains(.appleSpeech) })
      await VocabularyHarness.settle()
      check(
        "and its row moves up", (targets["languages-\(ModelID.appleSpeech.rawValue)"]?.minY ?? 0) < (row ?? 0)
      )
      await shot("installed")
    }

    private static func narrow(_ window: NSWindow, _ body: () async -> Void) async {
      window.setContentSize(NSSize(width: 768, height: 840))
      await VocabularyHarness.settle()
      await body()
      window.setContentSize(NSSize(width: 900, height: 840))
      await VocabularyHarness.settle()
    }

    private static func languages(_ model: ModelID, _ name: String, _ window: NSWindow, _ folder: URL) async {
      await click("languages-\(model.rawValue)", in: window)
      check("a click on \(model.name)'s languages lists them", popover(of: window) != nil)
      await VocabularyHarness.shot(name, window, folder)
      await close(window)
    }

    private static func speeds(_ window: NSWindow, _ folder: URL) async {
      await click("speeds", in: window)
      guard let popover = popover(of: window) else { return check("a click explains the speeds", false) }
      VocabularyHarness.looksActive(popover)
      await VocabularyHarness.shot("speeds", window, folder)
      for (tier, wait) in [("Instant", 179), ("Fast", 392), ("Slow", 1156)] {
        let start = ContinuousClock.now
        spoken = nil
        send(.keyDown, " ", 49, to: popover)
        check("\(tier): nothing shows while Space is down", spoken == nil)
        send(.keyUp, " ", 49, to: popover)
        for _ in 0..<300 where spoken == nil { try? await Task.sleep(for: .milliseconds(5)) }
        let shown = (spoken ?? start) - start
        check(
          "\(tier): the text comes \(wait) ms after Space (\(Int(shown / .milliseconds(1))) ms)",
          spoken != nil && shown >= .milliseconds(wait) && shown < .milliseconds(wait + 150))
        if tier != "Slow" { await VocabularyHarness.press(.down, in: popover) }
      }
      await VocabularyHarness.shot("speeds-tried", window, folder)
      await click("tier-fast", in: popover)
      spoken = nil
      await click("trial", in: popover)
      check("a click on the button shows the text too", await VocabularyHarness.wait { spoken != nil })
      await VocabularyHarness.shot("speeds-clicked", window, folder)
      await close(window)
    }

    /// When the speed guide last showed its sentence.
    static var spoken: ContinuousClock.Instant?

    private static func send(
      _ type: NSEvent.EventType, _ characters: String, _ code: UInt16, to window: NSWindow
    ) {
      let event = NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
      if let event { window.sendEvent(event) }
    }

    private static func check(_ name: String, _ passed: Bool) { VocabularyHarness.check(name, passed) }

    private static func popover(of window: NSWindow) -> NSWindow? {
      window.childWindows?.first { $0.isVisible }
    }

    private static func close(_ window: NSWindow) async {
      if let popover = popover(of: window) { await VocabularyHarness.press(.escape, in: popover) }
      popover(of: window)?.close()
      VocabularyHarness.looksActive(window)
      await VocabularyHarness.settle()
    }

    private static func click(_ target: String, in window: NSWindow) async {
      guard let place = place(of: target, in: window) else { return }
      await VocabularyHarness.mouse(in: window, at: place)
      await VocabularyHarness.settle()
    }

    /// Moves the pointer there for the app only: the user's stays where it is.
    private static func hover(_ target: String, in window: NSWindow) async {
      guard let place = place(of: target, in: window) else { return }
      VocabularyHarness.looksActive(window)
      pointsTo(place, in: window)
      _ = VocabularyHarness.find(NSView.self, in: window) { view in
        for area in view.trackingAreas where area.owner === view && area.options.contains(.mouseMoved) {
          let entered = NSEvent.enterExitEvent(
            with: .mouseEntered, location: place, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()),
            userData: nil)
          let moved = NSEvent.mouseEvent(
            with: .mouseMoved, location: place, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 0, pressure: 0)
          if let entered { view.mouseEntered(with: entered) }
          if let moved { view.mouseMoved(with: moved) }
        }
        return false
      }
      await VocabularyHarness.settle()
    }

    /// SwiftUI asks the window where the pointer is, so the user's own one must not answer.
    private static func pointsTo(_ place: NSPoint?, in window: NSWindow) {
      pointer = place ?? NSPoint(x: -1, y: -1)
      let answer: @convention(block) (AnyObject) -> NSPoint = { _ in MainActor.assumeIsolated { pointer } }
      class_replaceMethod(
        type(of: window), #selector(getter: NSWindow.mouseLocationOutsideOfEventStream),
        imp_implementationWithBlock(answer), "{CGPoint=dd}@:")
    }

    private static var pointer = NSPoint.zero

    /// The middle of a target, in window coordinates.
    private static func place(of target: String, in window: NSWindow) -> NSPoint? {
      guard let frame = targets[target], let content = window.contentView else {
        check("there is a \(target)", false)
        return nil
      }
      let host =
        VocabularyHarness.find(NSView.self, in: window) { $0.className.contains("HostingView") } ?? content
      let point = NSPoint(x: frame.midX, y: host.isFlipped ? frame.midY : host.bounds.height - frame.midY)
      return host.convert(point, to: nil)
    }
  }

  /// Stands in for Hugging Face, macOS's speech models and the engines.
  private final class World: ModelFetching, SystemModelStore {
    enum Weather: Sendable {
      /// A download stops partway and waits to be cancelled. A model loads at once.
      case fine
      case offline
      case slowLoad
      case brokenLoad
    }

    private let weather = Mutex(Weather.fine)
    private let installed = Mutex<Set<SystemModel>>([.dictation])

    func set(_ next: Weather) { weather.withLock { $0 = next } }

    func fetch(_ url: URL, to destination: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
      if weather.withLock({ $0 }) == .offline { throw DownloadError.offline }
      guard url.lastPathComponent == "weight.bin" else { return }
      progress(204_000_000)
      do { try await Task.sleep(for: .seconds(3600)) } catch { throw DownloadError.cancelled }
    }

    func load(_: ResolvedModel) async throws(TranscriptionError) -> any Transcriber {
      while weather.withLock({ $0 }) == .slowLoad { try? await Task.sleep(for: .milliseconds(50)) }
      if weather.withLock({ $0 }) == .brokenLoad { throw .engineFailed }
      return Silent()
    }

    func isAvailable(_: SystemModel) -> Bool { true }

    func supportedLocales(_: SystemModel) async -> [Locale] {
      """
      ar_SA da_DK de_AT de_CH de_DE en_AU en_CA en_GB en_IE en_IN en_NZ en_SG en_US en_ZA es_CL es_ES es_MX \
      es_US fi_FI fr_BE fr_CA fr_CH fr_FR he_IL it_CH it_IT ja_JP ko_KR ms_MY nb_NO nl_BE nl_NL pl_PL pt_BR \
      pt_PT ru_RU sv_SE th_TH tr_TR vi_VN yue_CN zh_CN zh_HK zh_TW
      """.split(separator: " ").map { Locale(identifier: String($0)) }
    }

    func isInstalled(_ model: SystemModel, locale: Locale) async -> Bool {
      installed.withLock { $0.contains(model) }
    }

    func install(
      _ model: SystemModel, locale: Locale, progress: @escaping @Sendable (DownloadProgress) -> Void
    ) async throws(SystemInstallError) {
      _ = installed.withLock { $0.insert(model) }
    }

    func release(_: Locale) async {}
  }

  private struct Silent: Transcriber {
    func transcribe(_: [Float]) async throws(TranscriptionError) -> String { "" }
  }
#endif

extension View {
  /// Tells the Debug build's `ModelsHarness` where this view is, so it can click it.
  func harnessTarget(_ name: String) -> some View {
    #if DEBUG
      onGeometryChange(for: CGRect.self) {
        $0.frame(in: .global)
      } action: {
        ModelsHarness.targets[name] = $0
      }
    #else
      self
    #endif
  }
}
