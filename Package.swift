// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BakerCalc",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "BakerCalcCore", targets: ["BakerCalcCore"]),
        .executable(name: "BakerCalc", targets: ["BakerCalcApp"])
    ],
    targets: [
        .target(
            name: "BakerCalcCore",
            path: "Sources/BakerCalcCore"
        ),
        .executableTarget(
            name: "BakerCalcApp",
            dependencies: ["BakerCalcCore"],
            path: "Sources/BakerCalcApp"
        ),
        .testTarget(
            name: "BakerCalcCoreTests",
            dependencies: ["BakerCalcCore"],
            path: "Tests/BakerCalcCoreTests"
        )
    ]
)
