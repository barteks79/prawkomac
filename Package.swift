// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
]
#if os(macOS)
// Sama logika (Core) buduje się i testuje też na Linuksie; aplikacja wymaga macOS.
targets.append(.executableTarget(name: "SzybkiePrawko", dependencies: ["Core"], path: "Sources/App"))
#endif

let package = Package(name: "SzybkiePrawko", platforms: [.macOS(.v13)], targets: targets)
