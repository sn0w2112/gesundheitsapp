// swift-tools-version: 5.9
import PackageDescription

// HealthCore enthält die reine Logik der App (Modelle, Berechnungen, Datenquellen).
// Kein SwiftUI, kein SwiftData: dadurch lässt sich alles schnell per Unit-Test prüfen.
let package = Package(
    name: "HealthCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "HealthCore", targets: ["HealthCore"])
    ],
    targets: [
        .target(name: "HealthCore"),
        .testTarget(name: "HealthCoreTests", dependencies: ["HealthCore"])
    ]
)
