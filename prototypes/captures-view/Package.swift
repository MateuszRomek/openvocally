// swift-tools-version: 6.2
import PackageDescription

// Throwaway prototype for the transcript captures view. Not part of the app; delete it once the
// decision is recorded.

let package = Package(
  name: "CapturesViewLab",
  platforms: [.macOS(.v15)],
  targets: [
    .executableTarget(
      name: "CapturesViewLab",
      swiftSettings: [
        .treatAllWarnings(as: .error),
        .defaultIsolation(MainActor.self),
      ]
    )
  ]
)
