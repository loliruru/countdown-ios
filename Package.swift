// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CountdownCore",
    platforms: [.iOS(.v26), .macOS(.v15)],
    products: [.library(name: "CountdownCore", targets: ["CountdownCore"])],
    targets: [
        .target(name: "CountdownCore", path: "Countdown/Domain"),
        .testTarget(name: "CountdownCoreTests", dependencies: ["CountdownCore"], path: "Tests/Domain")
    ]
)
