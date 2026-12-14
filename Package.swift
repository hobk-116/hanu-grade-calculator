// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "GradeCalculator",
    platforms: [
        .macOS(.v27),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "GradeCalculatorCore",
            targets: ["GradeCalculatorCore"]
        ),
        .executable(
            name: "GradeCalculator",
            targets: ["GradeCalculator"]
        )
    ],
    targets: [
        .target(
            name: "GradeCalculatorCore",
            path: "Sources/GradeCalculatorCore"
        ),
        .executableTarget(
            name: "GradeCalculator",
            dependencies: ["GradeCalculatorCore"],
            path: "Sources/GradeCalculator"
        ),
        .testTarget(
            name: "GradeCalculatorTests",
            dependencies: ["GradeCalculatorCore"],
            path: "Tests/GradeCalculatorTests"
        )
    ]
)
