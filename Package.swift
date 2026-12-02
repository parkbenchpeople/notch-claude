// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchClaude",
    platforms: [.macOS(.v14)],
    targets: [
        // Bundled copy of DynamicNotchKit 1.1.0 (MIT), patched to build without the full Xcode app.
        .target(
            name: "DynamicNotchKit",
            path: "Vendor/DynamicNotchKit",
            exclude: ["LICENSE", "README-NotchClaude.md"]
        ),
        .executableTarget(
            name: "NotchClaude",
            dependencies: ["DynamicNotchKit"],
            path: "Sources/NotchClaude"
        ),
    ],
    swiftLanguageModes: [.v5]
)
