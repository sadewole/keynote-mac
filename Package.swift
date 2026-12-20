// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Keynote",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Keynote", targets: ["Keynote"]),
        .library(name: "KeynoteCore", targets: ["KeynoteCore"])
    ],
    targets: [
        .target(
            name: "KeynoteCore",
            path: "Sources/KeynoteCore"
        ),
        .executableTarget(
            name: "Keynote",
            dependencies: ["KeynoteCore"],
            path: "Sources/KeynoteApp"
        ),
        .testTarget(
            name: "KeynoteCoreTests",
            dependencies: ["KeynoteCore"],
            path: "Tests/KeynoteCoreTests"
        )
    ]
)
