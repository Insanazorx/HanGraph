// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HanGraph",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "HanGraphCore", targets: ["HanGraphCore"])],
    dependencies: [.package(path: "Vendor/SwiftFSRS")],
    targets: [
        .systemLibrary(name: "CSQLite", path: "Data/CSQLite", pkgConfig: "sqlite3"),
        .target(
            name: "HanGraphCore",
            dependencies: ["CSQLite", .product(name: "FSRS", package: "SwiftFSRS")],
            path: ".",
            exclude: ["App", "Features", "Scripts", "Tests", "docs", "reference-ui", "Vendor",
                      "HanGraph.xcodeproj", "AGENTS.md", "README.md"],
            sources: ["Domain", "Data/SQLite"],
            resources: [.copy("Resources")]
        ),
        .testTarget(name: "HanGraphCoreTests", dependencies: ["HanGraphCore", "CSQLite"])
    ]
)
