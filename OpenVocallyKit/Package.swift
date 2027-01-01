// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
  .treatAllWarnings(as: .error),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

/// Out of Release builds until the feature is done (`scripts/check-feature-flags.sh --help`).
let learnFromEdits: SwiftSetting = .define("FEATURE_LEARN_FROM_EDITS", .when(configuration: .debug))

let package = Package(
  name: "OpenVocallyKit",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "AudioCapture", targets: ["AudioCapture"]),
    .library(name: "DictationCore", targets: ["DictationCore"]),
    .library(name: "Hotkeys", targets: ["Hotkeys"]),
    .library(name: "Paste", targets: ["Paste"]),
    .library(name: "Overlay", targets: ["Overlay"]),
    .library(name: "Dictation", targets: ["Dictation"]),
    .library(name: "Models", targets: ["Models"]),
    .library(name: "Transcription", targets: ["Transcription"]),
    .library(name: "SoundCues", targets: ["SoundCues"]),
    .library(name: "DesignSystem", targets: ["DesignSystem"]),
    .library(name: "Storage", targets: ["Storage"]),
    .library(name: "Reporting", targets: ["Reporting"]),
    .library(name: "Diagnostics", targets: ["Diagnostics"]),
    .library(name: "Vocabulary", targets: ["Vocabulary", "VocabularyCore"]),
    .library(name: "EditLearning", targets: ["EditLearning"]),
  ],
  dependencies: [
    // The app only transcribes, so no traits: they add FluidAudio's TTS, diarizer and NemoTextProcessing.
    .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8", traits: []),
    .package(url: "https://github.com/groue/GRDB.swift", exact: "7.11.1"),
  ],
  targets: [
    .target(
      name: "AudioCapture", dependencies: ["DictationCore"], swiftSettings: strict),
    .testTarget(
      name: "AudioCaptureTests", dependencies: ["AudioCapture", "DictationCore"], swiftSettings: strict),
    .target(name: "DictationCore", swiftSettings: strict + [learnFromEdits]),
    .testTarget(name: "DictationCoreTests", dependencies: ["DictationCore"], swiftSettings: strict),
    .target(name: "Hotkeys", dependencies: ["DictationCore"], swiftSettings: strict),
    .testTarget(name: "HotkeysTests", dependencies: ["Hotkeys", "DictationCore"], swiftSettings: strict),
    .target(
      name: "Transcription",
      dependencies: [
        "Models", .product(name: "FluidAudio", package: "FluidAudio"), "whisper",
      ],
      swiftSettings: strict
    ),
    // Built by scripts/whisper/build-xcframework.sh; run `make whisper` first.
    .binaryTarget(name: "whisper", path: "Vendor/whisper.xcframework"),
    .target(name: "Paste", dependencies: ["DictationCore"], swiftSettings: strict),
    .testTarget(name: "PasteTests", dependencies: ["Paste", "DictationCore"], swiftSettings: strict),
    .target(name: "DesignSystem", swiftSettings: strict),
    .testTarget(name: "DesignSystemTests", dependencies: ["DesignSystem"], swiftSettings: strict),
    .target(name: "OverlayCore", dependencies: ["DictationCore"], swiftSettings: strict + [learnFromEdits]),
    .testTarget(
      name: "OverlayCoreTests", dependencies: ["OverlayCore", "DictationCore"],
      swiftSettings: strict + [learnFromEdits]),
    .target(
      name: "Overlay", dependencies: ["DesignSystem", "DictationCore", "OverlayCore"],
      swiftSettings: strict + [learnFromEdits]),
    .testTarget(
      name: "OverlayTests", dependencies: ["AudioCapture", "Overlay", "DictationCore", "OverlayCore"],
      swiftSettings: strict + [learnFromEdits]),
    .target(
      name: "Dictation",
      dependencies: ["DictationCore", "AudioCapture", "Transcription", "Paste"],
      swiftSettings: strict + [learnFromEdits]
    ),
    .testTarget(
      name: "DictationTests",
      dependencies: ["AudioCapture", "Dictation", "DictationCore", "Hotkeys", "Paste", "Transcription"],
      swiftSettings: strict + [learnFromEdits]),
    .target(name: "SoundCues", dependencies: ["DictationCore"], swiftSettings: strict),
    .testTarget(name: "SoundCuesTests", dependencies: ["SoundCues", "DictationCore"], swiftSettings: strict),
    .target(
      name: "Storage",
      dependencies: [.product(name: "GRDB", package: "GRDB.swift"), "DictationCore", "Hotkeys", "Reporting"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "StorageTests",
      dependencies: [
        "Storage", "DictationCore", "Hotkeys", "Reporting", .product(name: "GRDB", package: "GRDB.swift"),
      ],
      resources: [.copy("Snapshots")],
      swiftSettings: strict),
    .target(name: "Reporting", swiftSettings: strict),
    .testTarget(name: "ReportingTests", dependencies: ["Reporting"], swiftSettings: strict),
    .target(name: "Diagnostics", swiftSettings: strict),
    .testTarget(name: "DiagnosticsTests", dependencies: ["Diagnostics"], swiftSettings: strict),
    .target(name: "VocabularyCore", swiftSettings: strict + [learnFromEdits]),
    .testTarget(name: "VocabularyCoreTests", dependencies: ["VocabularyCore"], swiftSettings: strict),
    .target(
      name: "Vocabulary", dependencies: ["DictationCore", "VocabularyCore"],
      swiftSettings: strict + [learnFromEdits]),
    .testTarget(
      name: "VocabularyTests", dependencies: ["DictationCore", "Vocabulary", "VocabularyCore"],
      swiftSettings: strict + [learnFromEdits]),
    .target(
      name: "EditLearning", dependencies: ["DictationCore", "Paste", "Vocabulary", "VocabularyCore"],
      swiftSettings: strict + [learnFromEdits]),
    .testTarget(
      name: "EditLearningTests",
      dependencies: ["DictationCore", "EditLearning", "Vocabulary", "VocabularyCore"],
      swiftSettings: strict + [learnFromEdits]),
    .target(name: "Models", swiftSettings: strict),
    // Fixture models and a fake fetcher, shared by the Models and Transcription tests.
    .target(
      name: "ModelsTestSupport", dependencies: ["Models"], path: "Tests/ModelsTestSupport",
      swiftSettings: strict),
    .testTarget(
      name: "ModelsTests", dependencies: ["Models", "ModelsTestSupport"], swiftSettings: strict),
    .testTarget(
      name: "TranscriptionTests",
      dependencies: ["Models", "ModelsTestSupport", "Transcription"],
      swiftSettings: strict),
  ]
)
