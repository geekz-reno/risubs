// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Risubs",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "RisubsCore", targets: ["RisubsCore"]),
        .executable(name: "RisubsApp", targets: ["RisubsApp"])
    ],
    targets: [
        .target(
            name: "RisubsCore"
        ),
        .executableTarget(
            name: "RisubsApp",
            dependencies: ["RisubsCore"]
        ),
        .testTarget(
            name: "RisubsCoreTests",
            dependencies: ["RisubsCore"]
        )
    ]
)
