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
        url: "https://github.com/JackCaow/OpenPane/releases/download/v0.1.10/OpenPaneRuntime.zip",
        checksum: "a67b07a11fcad6091168163bbad06e5dda15524b6b9aaf4da58f2b5e49205bbf"
    )

let package = Package(
    name: "openpane",
    platforms: [.iOS(.v15)],
    products: [.library(name: "openpane", targets: ["openpane", "OpenPaneRuntime"])],
    targets: [runtime, .target(name: "openpane", dependencies: ["OpenPaneRuntime"])]
)
