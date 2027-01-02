// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "Nautilus", platforms: [.macOS(.v13)],
  targets: [
    .target(name: "History", path: "History"),
    .executableTarget(name: "Nautilus", dependencies: ["History"], path: "Sources"),
    .executableTarget(name: "NautilusEngine", dependencies: ["History"], path: "Engine"),
  ])
