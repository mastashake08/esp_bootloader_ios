// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BootloaderKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BootloaderKit", targets: ["BootloaderKit"])],
    targets: [
        .target(name: "BootloaderKit"),
        .testTarget(name: "BootloaderKitTests", dependencies: ["BootloaderKit"]),
    ]
)
