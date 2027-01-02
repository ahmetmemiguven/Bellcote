// swift-tools-version:5.9
import Foundation
import PackageDescription

// Build switches, read from the environment (build.sh passes them through):
//   BELLCOTE_NO_SPARKLE=1   no Sparkle: the package is not a dependency and update UI is left out
//   BELLCOTE_NO_DONATION=1  no donation link
//   BELLCOTE_NO_PRIVATE_API=1  public API only: no private AppKit methods
// An Extras/Sources folder, when present, is built as the BellcoteExtras target and linked in.
// build.sh gives every combination its own --scratch-path and a manifest cache inside it, so builds never mix.
let env = ProcessInfo.processInfo.environment
let noSparkle = env["BELLCOTE_NO_SPARKLE"] == "1"
let noDonation = env["BELLCOTE_NO_DONATION"] == "1"
let noPrivateAPI = env["BELLCOTE_NO_PRIVATE_API"] == "1"
let hasExtras = FileManager.default.fileExists(atPath: Context.packageDirectory + "/Extras/Sources")

var appDependencies: [Target.Dependency] = ["AppAccess"]
var swiftSettings: [SwiftSetting] = []
if noSparkle {
    swiftSettings.append(.define("NO_SPARKLE"))
} else {
    appDependencies.append(.product(name: "Sparkle", package: "Sparkle"))
}
if noDonation { swiftSettings.append(.define("NO_DONATION")) }
if noPrivateAPI { swiftSettings.append(.define("NO_PRIVATE_API")) }
if hasExtras { appDependencies.append("BellcoteExtras") }

var targets: [Target] = [
    // The access types, in their own target so the optional extras target can use them too.
    .target(name: "AppAccess", path: "Sources/AppAccess"),
    .executableTarget(
        name: "Bellcote",
        dependencies: appDependencies,
        path: "Sources/Bellcote",
        swiftSettings: swiftSettings
    ),
    .testTarget(name: "BellcoteTests", dependencies: ["Bellcote", "AppAccess"], path: "Tests/BellcoteTests",
                swiftSettings: swiftSettings),
]
if hasExtras {
    targets.append(.target(name: "BellcoteExtras", dependencies: ["AppAccess"], path: "Extras/Sources",
                           resources: [.process("Resources")]))
    if FileManager.default.fileExists(atPath: Context.packageDirectory + "/Extras/Tests") {
        targets.append(.testTarget(name: "ExtrasTests", dependencies: ["BellcoteExtras", "AppAccess"],
                                   path: "Extras/Tests"))
    }
}

let package = Package(
    name: "Bellcote",
    platforms: [.macOS("26.0")],
    dependencies: noSparkle ? [] : [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: targets
)
