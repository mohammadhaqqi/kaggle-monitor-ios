// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "KaggleMonitor",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // An xtool project contains exactly one library product: the main app.
        .library(
            name: "KaggleMonitor",
            targets: ["KaggleMonitor"]
        ),
    ],
    targets: [
        .target(
            name: "KaggleMonitor"
        ),
    ],
    // Swift 5 language mode: the app is plain SwiftUI and doesn't need strict Sendable checking.
    swiftLanguageModes: [.v5]
)
