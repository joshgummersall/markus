// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Markus",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-cmark", exact: "0.9.0"),
        .package(url: "https://github.com/dduan/TOMLDecoder", exact: "0.4.5"),
    ],
    targets: [
        // Everything that works without a window: parsing, settings, links, file watching.
        .target(
            name: "MarkusCore",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
                .product(name: "TOMLDecoder", package: "TOMLDecoder"),
            ]
        ),
        // The AppKit app.
        .executableTarget(
            name: "Markus",
            dependencies: ["MarkusCore"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "MarkusTests", dependencies: ["Markus", "MarkusCore"]),
    ]
)
