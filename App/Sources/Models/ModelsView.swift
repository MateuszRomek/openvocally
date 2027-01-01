import AppKit
import DesignSystem
import Models
import SwiftUI
import Transcription

/// Every model, with the ones on this Mac first. The active one carries an Active tag, so its state
/// lives in its own row instead of a separate card.
struct ModelsView: View {
  let library: ModelLibrary
  @State private var deleting: ModelID?
  @State private var refusal: String?

  var body: some View {
    let places = ModelPlace.allCases.filter { !library.models(in: $0).isEmpty }
    Form {
      ForEach(places, id: \.self) { place in
        Section {
          ForEach(library.models(in: place)) { model in
            ModelRow(library: library, model: model, delete: { deleting = model })
          }
        } header: {
          HStack {
            Text(place.title)
            Spacer()
            if place == places.first { SpeedGuideButton().harnessTarget("speeds") }
          }
        }
      }
    }
    .formStyle(.grouped)
    .motion(.windowUnfold, value: library.models(in: .onThisMac))
    .navigationTitle("Models")
    .confirmationDialog(
      deleting.map { "Delete \($0.name)?" } ?? "", isPresented: isDeleting, presenting: deleting
    ) { model in
      Button("Delete", role: .destructive) { delete(model) }
    } message: { model in
      Text(deleteMessage(model))
    }
    .alert(
      "Couldn't delete the model", isPresented: isRefused, presenting: refusal,
      actions: { _ in Button("OK") {} }, message: { Text($0) })
  }

  private var isDeleting: Binding<Bool> {
    Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
  }

  private var isRefused: Binding<Bool> {
    Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } })
  }

  private func deleteMessage(_ model: ModelID) -> String {
    let size = library.state(of: model).downloadSize?.formatted(.byteCount(style: .file))
    let frees = "\(size.map { "This frees at least \($0). " } ?? "")You can download it again later."
    guard model == library.active, let replacement = library.replacement(for: model) else { return frees }
    return "\(replacement.name) becomes the active model. \(frees)"
  }

  private func delete(_ model: ModelID) {
    Task {
      do throws(RemoveError) {
        try await library.remove(model)
      } catch {
        refusal = error.message(for: model)
      }
    }
  }
}

extension ModelPlace {
  fileprivate var title: String {
    switch self {
    case .onThisMac: "On this Mac"
    case .available: "Available to download"
    }
  }
}

extension Maker {
  /// Sized by eye, so the logos look equally large.
  fileprivate var logoWidth: CGFloat {
    switch self {
    case .nvidia: 24
    case .moondream: 24
    case .openai: 20
    case .cohere: 19
    case .apple: 20
    }
  }
}

private struct ModelRow: View {
  let library: ModelLibrary
  let model: ModelID
  let delete: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isLoadLong = false

  /// What the Active tag animates on: appearing on the model just picked, and Loading turning
  /// into Active in place.
  private struct ActiveBadge: Equatable {
    let shown: Bool
    let runtime: RuntimeState
  }

  private var current: ModelState { library.state(of: model) }
  private var isInstalled: Bool { current.readiness == .installed }
  private var isActive: Bool { current.isActive }
  private var isLoading: Bool { isActive && isInstalled && library.runtime == .loading }

  /// Fixed, so the speeds line up in every row and stay in place while a row's controls change.
  private static let speedWidth: CGFloat = 80
  private static let controlsWidth: CGFloat = 112

  var body: some View {
    VStack(alignment: .leading, spacing: Space.s.points) {
      HStack(spacing: Space.m.points) {
        LogoTile(Image(model.maker.logo), width: model.maker.logoWidth)
        description.frame(maxWidth: .infinity, alignment: .leading)
        speed.frame(width: Self.speedWidth, alignment: .leading)
        controls.frame(width: Self.controlsWidth, alignment: .trailing)
      }
      extras.padding(.leading, IconSize.detail.points + Space.m.points)
    }
    .padding(.vertical, Space.xxs)
    .contentShape(.rect)
    .motion(.windowUnfold, value: problem)
    .motion(.windowUnfold, value: isLoading && isLoadLong)
    .contextMenu { if current.isOnDisk { menuItems } }
    .task(id: isLoading) {
      isLoadLong = false
      guard isLoading, (try? await Task.sleep(for: Self.longLoad)) != nil else { return }
      isLoadLong = true
    }
  }

  /// A load after the first takes under a second, so only Core ML's compile gets the note.
  private static let longLoad = Duration.seconds(2)

  private var description: some View {
    VStack(alignment: .leading, spacing: Space.xxs.points) {
      Text(
        "\(Text(model.name).fontWeight(.medium)) \(Text("by \(model.maker.name)").foregroundStyle(.secondary))"
      )
      .textStyle(.body)
      .fixedSize(horizontal: false, vertical: true)
      Text(model.summary)
        .textStyle(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .harnessTarget("summary-\(model.rawValue)")
      facts
    }
  }

  /// The languages, then the download size or who installs it.
  private var facts: some View {
    let current = current
    return HStack(alignment: .firstTextBaseline, spacing: Space.xs.points) {
      if !current.languages.isEmpty {
        ModelLanguagesButton(name: model.name, languages: current.languages)
          .harnessTarget("languages-\(model.rawValue)")
        Text("·").foregroundStyle(.tertiary).accessibilityHidden(true)
      }
      Text(current.downloadSize?.formatted(.byteCount(style: .file)) ?? "Installed by macOS")
        .foregroundStyle(.secondary)
    }
    .textStyle(.callout)
  }

  private var speed: some View {
    VStack(alignment: .leading, spacing: Space.xs.points) {
      if let speed = model.speed {
        StepMeter(speed.level, of: ModelSpeed.allCases.count)
        Text(speed.name)
      } else {
        Text("Not measured")
      }
    }
    .textStyle(.callout)
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Speed, \(model.speed?.name ?? "not measured")")
  }

  /// The progress takes a line of its own, so the column stays narrow.
  private var controls: some View {
    VStack(alignment: .trailing, spacing: Space.s.points) {
      if case .installing(let progress) = current.readiness {
        DownloadProgressView(progress: progress).transition(.opacity)
      }
      HStack(spacing: Space.s.points) {
        if let activeTag {
          activeTag.fixedSize().transition(Motion.confirmEntrance(reduceMotion: reduceMotion))
        }
        trailing.transition(.opacity)
        if current.isOnDisk, current.files != nil { actions.transition(.opacity) }
      }
    }
    .motion(.windowReveal, value: state)
    .motion(.confirm, value: ActiveBadge(shown: activeTag != nil, runtime: library.runtime))
  }

  /// What a row shows only at times, or only for a system model.
  @ViewBuilder private var extras: some View {
    if current.language != nil { LanguageControl(library: library, model: model) }
    if isLoading, isLoadLong {
      Text("Getting ready. The first load can take up to a minute.")
        .textStyle(.callout)
        .foregroundStyle(.secondary)
        .transition(.opacity)
    }
    if let problem {
      HStack(alignment: .firstTextBaseline, spacing: Space.s.points) {
        StatusIcon(.attention)
        VStack(alignment: .leading, spacing: Space.s.points) {
          Text(problem)
            .textStyle(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          retry
        }
      }
      .transition(.opacity)
    }
  }

  /// What fixes the problem, right under the text that names it.
  @ViewBuilder private var retry: some View {
    let current = current
    switch state {
    case .recover:
      Button(current.recovery.title) { Task { await library.recover(model) } }
        .appButton()
        .disabled(current.installBlocker == .anotherInstall)
    case .retry:
      Button("Try Again") { library.install(model) }
        .appButton()
        .disabled(current.installBlocker != nil)
        .help(current.installBlocker?.help ?? "")
    case .downloading, .none, .use, .download:
      EmptyView()
    }
  }

  /// Only the active row is tagged, with the runtime's state once it is on disk. A model that won't
  /// load has no tag: its problem says that it is the active one.
  private var activeTag: Tag? {
    guard isActive, isInstalled else { return nil }
    switch library.runtime {
    case .loading: return Tag("Loading", systemImage: "hourglass")
    case .failed: return nil
    case .ready, .notInstalled: return Tag("Active", systemImage: "checkmark.circle.fill", tint: .success)
    }
  }

  private var problem: String? {
    let failure = current.failure?.message
    guard state == .recover else { return failure }
    return failure.map { "\(Recovery.loadFailure) \($0)" } ?? "\(Recovery.loadFailure) \(Recovery.nextLoad)"
  }

  /// What the row's trailing control shows. Changes between states crossfade, so a finished
  /// download or a new active model doesn't snap.
  private enum Trailing: Equatable {
    case downloading
    case recover
    case none
    case use
    case download
    case retry
  }

  private var state: Trailing {
    switch current.readiness {
    case .installing: .downloading
    case .checking: .none
    case .installed where isActive:
      if library.runtime == .failed { .recover } else { .none }
    case .installed: .use
    case .notInstalled: current.failure == nil ? .download : .retry
    }
  }

  @ViewBuilder private var trailing: some View {
    let current = current
    switch state {
    case .downloading:
      Button("Cancel", action: library.cancelInstall).appButton()
    case .recover, .retry, .none:
      EmptyView()
    case .use:
      Button("Use") { library.select(model) }
        .appButton()
    case .download:
      Button("Download") { library.install(model) }
        .appButton(isActive ? .primary : .secondary)
        .disabled(current.installBlocker != nil)
        .help(current.installBlocker?.help ?? "")
    }
  }

  /// Only files OpenVocally downloaded can be shown or deleted; macOS manages its own.
  @ViewBuilder private var menuItems: some View {
    let current = current
    if let files = current.files {
      Button("Show in Finder") {
        NSWorkspace.shared.activateFileViewerSelecting([files])
      }
      Divider()
      Button("Delete…", role: .destructive, action: delete).disabled(!current.canRemove)
    }
  }

  private var actions: some View {
    Menu {
      menuItems
    } label: {
      Image(systemName: "ellipsis.circle").imageScale(.large).foregroundStyle(.secondary)
    }
    .menuStyle(.button)
    .menuIndicator(.hidden)
    .appButton(.quiet)
    .fixedSize()
    .accessibilityLabel("More for \(model.name)")
  }
}

extension InstallBlocker {
  fileprivate var help: String {
    switch self {
    case .anotherInstall: "Another model is downloading. Finish or cancel it first."
    case .needsLanguage: "Choose a language first."
    }
  }
}

extension RemoveError {
  fileprivate func message(for model: ModelID) -> String {
    switch self {
    case .noReplacement: "\(model.name) is the only model you can dictate with. Download another model first."
    case .installing: "\(model.name) is downloading. Cancel the download first."
    case .notRemovable, .fileSystem:
      "OpenVocally couldn't remove the model files. Try again, or delete them in Finder."
    }
  }
}

private struct DownloadProgressView: View {
  let progress: DownloadProgress

  var body: some View {
    HStack(spacing: Space.s.points) {
      if let fraction = progress.fraction {
        ProgressView(value: fraction)
          .accessibilityLabel("Downloading")
        Text(fraction, format: .percent.precision(.fractionLength(0)))
          .textStyle(.callout)
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .frame(minWidth: 32, alignment: .trailing)
      } else {
        ProgressView().controlSize(.small)
        Text(progress == .verifying ? "Verifying" : "Downloading")
          .textStyle(.callout)
          .foregroundStyle(.secondary)
      }
    }
  }
}

extension ModelLibrary {
  /// No model can dictate yet: none is installed, or the active one failed to load.
  var needsModel: Bool {
    runtime == .notInstalled || runtime == .failed
  }

  /// The active model's state, shared by the Models screen and the Settings checklist.
  var status: Status {
    if case .installing = state(of: active).readiness { return .progress }
    switch runtime {
    case .ready: return .ok
    case .loading: return .progress
    case .notInstalled: return .attention
    case .failed: return .failed
    }
  }

  var statusDetail: String {
    let active = state(of: active)
    if case .installing(let progress) = active.readiness {
      if let fraction = progress.fraction {
        return "Downloading, \(fraction.formatted(.percent.precision(.fractionLength(0))))"
      }
      return progress == .verifying ? "Checking the download" : "Downloading"
    }
    switch runtime {
    case .ready: return "Ready to dictate"
    case .loading: return "Loading"
    case .notInstalled: return "Not downloaded yet. Download it below to start dictating."
    case .failed: return "\(Recovery.loadFailure) \(Recovery.nextLoad)"
    }
  }
}

extension Recovery {
  var title: String {
    switch self {
    case .downloadAgain: "Download Again"
    case .tryAgain: "Try Again"
    }
  }

  static let loadFailure = "Your active model couldn't load."
  static let nextLoad = "OpenVocally tries again on your next dictation."
}

extension InstallError {
  var message: String {
    switch self {
    case .download(let error): error.message
    case .system(let error): error.message
    }
  }
}

extension DownloadError {
  fileprivate var message: String {
    switch self {
    case .busy: "Another model is downloading. Finish or cancel it first."
    case .cancelled: "The download was cancelled."
    case .offline: "Couldn't reach Hugging Face. Check your connection and try again."
    case .server(let status): "Hugging Face answered with error \(status). Try again later."
    case .corrupted: "The download didn't match the published files, so nothing was installed. Try again."
    case .diskFull(let bytes):
      "Not enough disk space. The model needs \(bytes.formatted(.byteCount(style: .file))) free."
    case .fileSystem: "Couldn't save the model files. Try again."
    }
  }
}
