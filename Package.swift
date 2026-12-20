// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PasswortEntferner",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "PasswortEntferner", targets: ["PasswortEntferner"])
    ],
    targets: [
        .executableTarget(
            name: "PasswortEntferner",
            path: "Sources/PasswortEntferner"
        )
    ],
    swiftLanguageVersions: [.v5]
)
