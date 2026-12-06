// swift-tools-version: 5.9
import Foundation
import PackageDescription

let release = "https://github.com/JackCaow/OpenPane/releases/download/v0.1.3"
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

func framework(_ name: String, checksum: String) -> Target {
    let path = "dist/apple/\(name).xcframework"
    if FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) {
        return .binaryTarget(name: name, path: path)
    }
    return .binaryTarget(name: name, url: "\(release)/\(name).zip", checksum: checksum)
}

let package = Package(
    name: "OpenPane",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "OpenPane", targets: ["OpenPane", "OpenPaneRuntime"]),
        .library(name: "OpenPaneRuntime", targets: ["OpenPaneRuntime"]),
    ],
    targets: [
        framework("OpenPane", checksum: "d3e1130bb91126bc742ed58d2287cb9bec13101455252d36f9bbe2790dc67bbc"),
        framework("OpenPaneRuntime", checksum: "01135440f01af8e90cc0c22596f996bfbcdbd967d3a44615ebab5489f804427b"),
    ]
)
