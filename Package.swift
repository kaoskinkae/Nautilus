// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "Nautilus", platforms: [.macOS(.v13)],
  dependencies: [.package(url:"https://github.com/sparkle-project/Sparkle", exact:"2.11.2")],
  targets: [
    .target(name: "History", path: "History"),
    .executableTarget(name: "Nautilus", dependencies: ["History", "Sparkle"], path: "Sources", linkerSettings: [.unsafeFlags(["-Xlinker","-rpath","-Xlinker","@executable_path/../Frameworks"]) ]),
    .executableTarget(name: "NautilusEngine", dependencies: ["History"], path: "Engine"),
  ])
