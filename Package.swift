// swift-tools-version: 5.9
import Foundation
import PackageDescription

let release = "https://github.com/JackCaow/OpenPane/releases/download/v0.1.10"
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
    framework("OpenPane", checksum: "3140f8801803f1d6f7689cb2bbbd9d8c99714bc7705fd7a68d1ab0fcf061e674"),
    framework("OpenPaneRuntime", checksum: "a67b07a11fcad6091168163bbad06e5dda15524b6b9aaf4da58f2b5e49205bbf"),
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
