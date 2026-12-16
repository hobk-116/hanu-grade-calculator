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
        .executable(
            name: "HANUStudentDashboard",
            targets: ["HANUStudentDashboard"]
        )
    ],
    targets: [
        .target(
            name: "GradeCalculatorCore",
            path: "Sources/GradeCalculatorCore"
        ),
        .executableTarget(
            name: "HANUStudentDashboard",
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
