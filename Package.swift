// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MiniRegnskap",
    defaultLocalization: "nb",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MiniRegnskapCore", targets: ["MiniRegnskapCore"]),
        .executable(name: "MiniRegnskap", targets: ["MiniRegnskapApp"])
    ],
    targets: [
        .target(name: "MiniRegnskapCore"),
        .executableTarget(name: "MiniRegnskapApp", dependencies: ["MiniRegnskapCore"], resources: [.process("Resources"), .process("Assets.xcassets"), .copy("WebUI")]),
        .testTarget(name: "MiniRegnskapCoreTests", dependencies: ["MiniRegnskapCore"]),
        .testTarget(name: "MiniRegnskapAppTests", dependencies: ["MiniRegnskapApp", "MiniRegnskapCore"])
    ],
    swiftLanguageVersions: [.v5]
)
