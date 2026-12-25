// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Contrail",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.library(name: "FlightCore", targets: ["FlightCore"])],
    targets: [
        .target(name: "FlightCore"),
        .executableTarget(name: "Contrail", dependencies: ["FlightCore"]),
        .testTarget(name: "FlightCoreTests", dependencies: ["FlightCore"]),
    ],
    swiftLanguageModes: [.v5]
)
