// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "JetLagPlanner",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "JetLagPlanner", targets: ["JetLagPlanner"])],
    targets: [
        .target(name: "JetLagPlanner"),
        .testTarget(name: "JetLagPlannerTests", dependencies: ["JetLagPlanner"])
    ]
)
