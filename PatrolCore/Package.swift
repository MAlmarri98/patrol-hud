// swift-tools-version:6.2
// PatrolCore (WP0): pure Swift package. Swift stdlib + Foundation only, no Apple-only imports.
// Builds and tests on macOS, Linux and Windows. See docs/PLAN.md section 3.
import PackageDescription

let package = Package(
    name: "PatrolCore",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "PIDDecoding", targets: ["PIDDecoding"]),
        .library(name: "ELM327", targets: ["ELM327"]),
        .library(name: "VehicleState", targets: ["VehicleState"]),
        .library(name: "OBDSimulator", targets: ["OBDSimulator"]),
    ],
    targets: [
        // Dependency graph (acyclic): PIDDecoding <- ELM327 <- VehicleState; OBDSimulator -> PIDDecoding + ELM327.
        .target(name: "PIDDecoding"),
        .target(name: "ELM327", dependencies: ["PIDDecoding"]),
        .target(name: "VehicleState", dependencies: ["PIDDecoding", "ELM327"]),
        .target(name: "OBDSimulator", dependencies: ["PIDDecoding", "ELM327"]),

        .testTarget(name: "PIDDecodingTests", dependencies: ["PIDDecoding"]),
        .testTarget(name: "ELM327Tests", dependencies: ["ELM327", "PIDDecoding"]),
        .testTarget(name: "VehicleStateTests", dependencies: ["VehicleState", "ELM327", "PIDDecoding"]),
        .testTarget(name: "OBDSimulatorTests", dependencies: ["OBDSimulator", "ELM327", "PIDDecoding"]),
        .testTarget(
            name: "IntegrationTests",
            dependencies: ["OBDSimulator", "VehicleState", "ELM327", "PIDDecoding"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
