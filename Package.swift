// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "rebar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "rebar", targets: ["Rebar"]),
    ],
    targets: [
        .executableTarget(
            name: "Rebar",
            path: "Sources/Rebar",
            plugins: [.plugin(name: "GenerateVersion")]
        ),
        .plugin(
            name: "GenerateVersion",
            capability: .buildTool(),
            path: "Plugins/GenerateVersion"
        ),
        .testTarget(
            name: "RebarTests",
            dependencies: ["Rebar"],
            path: "Tests/RebarTests"
        ),
    ]
)
