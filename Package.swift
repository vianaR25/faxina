// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Faxina",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CScan"),
        .target(name: "FaxinaCore", dependencies: ["CScan"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "Faxina", dependencies: ["FaxinaCore"]),
        .executableTarget(name: "faxina-cli", dependencies: ["FaxinaCore"]),
        .testTarget(name: "FaxinaCoreTests", dependencies: ["FaxinaCore"]),
    ]
)
