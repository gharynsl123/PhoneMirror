// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PhoneMirror",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "PhoneMirror", path: "Sources/PhoneMirror")
    ]
)
