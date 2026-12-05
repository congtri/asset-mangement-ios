// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AssetLedgerCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v13),
    ],
    products: [
        .library(name: "AssetLedgerCore", targets: ["AssetLedgerCore"]),
    ],
    targets: [
        .target(
            name: "AssetLedgerCore",
            path: "AssetLedger/Core"
        ),
        .testTarget(
            name: "AssetLedgerCoreTests",
            dependencies: ["AssetLedgerCore"],
            path: "Tests/AssetLedgerCoreTests"
        ),
    ]
)
