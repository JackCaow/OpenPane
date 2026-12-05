// swift-tools-version: 5.9
import Foundation
import PackageDescription

let localRuntime = "OpenPaneRuntime.xcframework"
let manifestDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let runtime: Target = FileManager.default.fileExists(atPath: manifestDirectory.appendingPathComponent(localRuntime).path)
    ? .binaryTarget(name: "OpenPaneRuntime", path: localRuntime)
    : .binaryTarget(
        name: "OpenPaneRuntime",
        url: "https://github.com/JackCaow/OpenPane/releases/download/v0.1.1/OpenPaneRuntime.zip",
        checksum: "01135440f01af8e90cc0c22596f996bfbcdbd967d3a44615ebab5489f804427b"
    )

let package = Package(
    name: "openpane",
    platforms: [.iOS(.v17)],
    products: [.library(name: "openpane", targets: ["openpane", "OpenPaneRuntime"])],
    targets: [runtime, .target(name: "openpane", dependencies: ["OpenPaneRuntime"])]
)
