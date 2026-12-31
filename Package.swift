// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Decklet",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Decklet", path: "Sources")]
)
