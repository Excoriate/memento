// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Memento", platforms: [.macOS(.v14)],
  targets: [
    .target(name: "MementoCore"),
    .executableTarget(
      name: "Memento", dependencies: ["MementoCore"], resources: [.process("Vendor")]),
    .testTarget(name: "MementoTests", dependencies: ["Memento", "MementoCore"]),
    .testTarget(name: "MementoCoreTests", dependencies: ["MementoCore"]),
  ])
