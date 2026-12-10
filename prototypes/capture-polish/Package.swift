// swift-tools-version: 6.2
import PackageDescription

// Throwaway prototype for the capture bar groups and the notch capture pill list. Not part of
// the app; delete it once the decision is recorded.

let package = Package(
  name: "CapturePolishLab",
  platforms: [.macOS(.v15)],
  targets: [
    .executableTarget(
      name: "CapturePolishLab",
      swiftSettings: [
        .treatAllWarnings(as: .error),
        .defaultIsolation(MainActor.self),
      ]
    )
  ]
)
