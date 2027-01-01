// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "Nautilus", platforms: [.macOS(.v13)],
  targets: [
    .executableTarget(name: "Nautilus", path: "Sources"),
    .executableTarget(name: "NautilusEngine", path: "Engine"),
  ])
