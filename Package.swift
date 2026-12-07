// swift-tools-version: 5.9
import Foundation
import PackageDescription

let release = "https://github.com/JackCaow/OpenPane/releases/download/v0.1.4"
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let localDirectory = "dist/apple-ios15"
let hasLocalSDK = ["OpenPane", "OpenPaneRuntime"].allSatisfy { name in
    let path = "\(localDirectory)/\(name).xcframework"
    return FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
}

func framework(_ name: String, checksum: String) -> Target {
    if hasLocalSDK {
        return .binaryTarget(name: name, path: "\(localDirectory)/\(name).xcframework")
    }
    return .binaryTarget(name: name, url: "\(release)/\(name).zip", checksum: checksum)
}

let macSDK = "dist/macos-sdk/OpenPaneMacOS.xcframework"
let hasMacSDK = FileManager.default.fileExists(atPath: root.appendingPathComponent(macSDK).path)
var products: [Product] = [
    .library(name: "OpenPane", targets: ["OpenPane", "OpenPaneRuntime"]),
    .library(name: "OpenPaneRuntime", targets: ["OpenPaneRuntime"]),
]
var targets: [Target] = [
    framework("OpenPane", checksum: "25edfff3400fab71e4870605e76eadfe320eaa5472b1905c7ea03dea78f30151"),
    framework("OpenPaneRuntime", checksum: "f6176ba7effaac03fa04c8eb699a1c90ccaff7b1ede52e80cabc9d6a7634292f"),
]
if hasMacSDK {
    products.append(.library(name: "OpenPaneMacOS", targets: ["OpenPaneMacOS"]))
    targets.append(.binaryTarget(name: "OpenPaneMacOS", path: macSDK))
}

let package = Package(
    name: "OpenPane",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: products,
    targets: targets
)
