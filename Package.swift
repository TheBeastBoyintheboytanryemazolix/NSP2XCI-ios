// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NSP2XCICore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "NSP2XCICore", targets: ["NSP2XCICore"])
    ],
    targets: [
        .target(name: "NSP2XCICore"),
        .testTarget(name: "NSP2XCICoreTests", dependencies: ["NSP2XCICore"])
    ]
)
