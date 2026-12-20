// swift-tools-version: 5.9
import PackageDescription

// Portable tests for the exact models used by the iPhone app. Xcode's native
// project remains the app installation path; this package has no UI target.
let package = Package(
    name: "PurlBloomCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "PurlBloomCore", targets: ["PurlBloomCore"])],
    targets: [
        .target(name: "PurlBloomCore", path: "Core"),
        .testTarget(name: "PurlBloomCoreTests", dependencies: ["PurlBloomCore"], path: "Tests", exclude: ["Core-Test-Results.txt"])
    ]
)
