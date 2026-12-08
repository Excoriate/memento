// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Memento", platforms: [.macOS(.v14)],
  products: [.executable(name: "memento-cli", targets: ["MementoCLI"])],
  dependencies: [
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
  ],
  targets: [
    .target(name: "MementoCore"),
    .executableTarget(name: "MementoCLI", dependencies: ["MementoCore"]),
    .testTarget(name: "MementoCLITests", dependencies: ["MementoCLI", "MementoCore"]),
    .executableTarget(
      name: "Memento",
      dependencies: ["MementoCore", .product(name: "Sparkle", package: "Sparkle")],
      resources: [.process("Vendor")]),
    .testTarget(name: "MementoTests", dependencies: ["Memento", "MementoCore"]),
    .testTarget(name: "MementoCoreTests", dependencies: ["MementoCore"]),
  ])
