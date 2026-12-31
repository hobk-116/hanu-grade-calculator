// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "HANUStudentDashboard",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "GradeCalculatorCore",
            targets: ["GradeCalculatorCore"]
        ),
        .library(
            name: "GradeCalculatorSymbols",
            targets: ["GradeCalculatorSymbols"]
        ),
        .executable(
            name: "HANUStudentDashboard",
            targets: ["HANUStudentDashboard"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/edwardsanchez/sf-giant", from: "1.2.0")
    ],
    targets: [
        .target(
            name: "GradeCalculatorCore",
            path: "Sources/GradeCalculatorCore"
        ),
        .target(
            name: "GradeCalculatorSymbols",
            dependencies: [
                .product(name: "SFGiant", package: "sf-giant")
            ],
            path: "Sources/GradeCalculatorSymbols",
            plugins: [
                .plugin(name: "SFGiantBaker", package: "sf-giant")
            ]
        ),
        .executableTarget(
            name: "HANUStudentDashboard",
            dependencies: ["GradeCalculatorCore", "GradeCalculatorSymbols"],
            path: "Sources/GradeCalculator"
        ),
        .testTarget(
            name: "GradeCalculatorTests",
            dependencies: ["GradeCalculatorCore"],
            path: "Tests/GradeCalculatorTests"
        ),
        .testTarget(
            name: "GradeCalculatorSymbolTests",
            dependencies: ["GradeCalculatorCore", "GradeCalculatorSymbols"],
            path: "Tests/GradeCalculatorSymbolTests"
        )
    ]
)
