// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnkiWidget",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "AnkiWidget", targets: ["AnkiWidget"])
    ],
    targets: [
        .executableTarget(
            name: "AnkiWidget",
            path: "Sources/AnkiWidget"
        )
    ]
)
