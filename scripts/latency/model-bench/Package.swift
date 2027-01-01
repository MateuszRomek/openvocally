// swift-tools-version: 6.2
import PackageDescription

let strict: [SwiftSetting] = [
  .treatAllWarnings(as: .error), .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
  name: "model-bench",
  platforms: [.macOS(.v26)],
  products: [
    .executable(name: "model-bench", targets: ["model-bench"]),
    .executable(name: "correct-texts", targets: ["correct-texts"]),
    .executable(name: "score-edits", targets: ["score-edits"]),
  ],
  dependencies: [.package(path: "../../../OpenVocallyKit")],
  targets: [
    .executableTarget(
      name: "model-bench",
      dependencies: [
        .product(name: "Models", package: "OpenVocallyKit"),
        .product(name: "Transcription", package: "OpenVocallyKit"),
      ],
      swiftSettings: strict
    ),
    .executableTarget(
      name: "correct-texts",
      dependencies: [.product(name: "Vocabulary", package: "OpenVocallyKit")],
      swiftSettings: strict),
    .executableTarget(
      name: "score-edits",
      dependencies: [
        .product(name: "DictationCore", package: "OpenVocallyKit"),
        .product(name: "Vocabulary", package: "OpenVocallyKit"),
      ],
      swiftSettings: strict),
    .testTarget(name: "model-benchTests", dependencies: ["model-bench"], swiftSettings: strict),
  ]
)
