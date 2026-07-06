// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BrowserTabSearch",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", from: "2.0.0")
    ],
    targets: [
        .executableTarget(
            name: "BrowserTabSearch",
            dependencies: [
                .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts")
            ],
            resources: [.copy("Resources")]
        ),
        .testTarget(
            name: "BrowserTabSearchTests",
            dependencies: ["BrowserTabSearch"]
        )
    ]
)
