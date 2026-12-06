// swift-tools-version: 5.9
import Foundation
import PackageDescription

let localRuntime = "OpenPaneRuntime.xcframework"
let manifestDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let localFramework = manifestDirectory.appendingPathComponent(localRuntime + "/ios-arm64/OpenPaneRuntime.framework")
let localInfo = try? Data(contentsOf: localFramework.appendingPathComponent("Info.plist"))
let properties = localInfo.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) }
let localMinimum = (properties as? [String: Any])?["MinimumOSVersion"] as? String
let hasLocalRuntime = localMinimum == "15.0"
let runtime: Target = hasLocalRuntime
    ? .binaryTarget(name: "OpenPaneRuntime", path: localRuntime)
    : .binaryTarget(
        name: "OpenPaneRuntime",
        url: "https://github.com/JackCaow/OpenPane/releases/download/v0.1.4/OpenPaneRuntime.zip",
        checksum: "f6176ba7effaac03fa04c8eb699a1c90ccaff7b1ede52e80cabc9d6a7634292f"
    )

let package = Package(
    name: "openpane",
    platforms: [.iOS(.v15)],
    products: [.library(name: "openpane", targets: ["openpane", "OpenPaneRuntime"])],
    targets: [runtime, .target(name: "openpane", dependencies: ["OpenPaneRuntime"])]
)
