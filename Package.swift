// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FloxIsland",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "FloxIsland", targets: ["FloxIsland"])],
    dependencies: [.package(url: "https://github.com/jpsim/Yams.git", exact: "6.2.2")],
    targets: [
        .target(name: "Hardware", linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreGraphics"), .linkedFramework("Foundation")]),
        .executableTarget(name: "FloxIsland", dependencies: ["Hardware", "Yams"],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "FloxIslandTests", dependencies: ["FloxIsland"],
                    swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
