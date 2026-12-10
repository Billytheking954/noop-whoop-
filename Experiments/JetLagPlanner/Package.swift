// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "JetLagPlanner",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "JetLagPlanner", targets: ["JetLagPlanner"]),
               .executable(name: "jetlag-simulate", targets: ["JetLagSimulation"])],
    targets: [
        .target(name: "JetLagPlanner"),
        .executableTarget(name: "JetLagSimulation", dependencies: ["JetLagPlanner"]),
        .testTarget(name: "JetLagPlannerTests", dependencies: ["JetLagPlanner"])
    ]
)
