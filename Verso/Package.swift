// swift-tools-version: 5.9
import PackageDescription

let package = Package(name: "Verso", platforms: [.macOS(.v13)], products: [
    .executable(name: "Verso", targets: ["Verso"])
], targets: [
    .executableTarget(name: "Verso"),
    .testTarget(name: "VersoTests", dependencies: ["Verso"])
])
