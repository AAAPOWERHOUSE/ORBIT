// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Orbit",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Orbit", targets: ["Orbit"]),
        .executable(name: "OrbitArtwork", targets: ["OrbitArtwork"])
    ],
    targets: [
        .executableTarget(name: "Orbit"),
        .executableTarget(name: "OrbitArtwork", path: "Tools")
    ]
)
