// swift-tools-version: 6.2
import PackageDescription

// Throwaway prototype for the capture toolbar. Not part of the app; delete it once the decision
// is recorded.

let package = Package(
  name: "CaptureToolbarLab",
  platforms: [.macOS(.v15)],
  targets: [
    .executableTarget(
      name: "CaptureToolbarLab",
      swiftSettings: [
        .treatAllWarnings(as: .error),
        .defaultIsolation(MainActor.self),
      ]
    )
  ]
)
