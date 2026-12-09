// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "KeyLens",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "KeyLens", targets: ["KeyLens"]),
    ],
    targets: [
        .executableTarget(
            name: "KeyLens",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        .testTarget(
            name: "KeyLensTests",
            dependencies: ["KeyLens"]
        ),
    ]
)
