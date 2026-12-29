// swift-tools-version: 5.10
import PackageDescription
let package = Package(
    name: "Rove",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Rove", targets: ["Rove"])],
    dependencies: [.package(url: "https://github.com/Lakr233/libghostty-spm.git", exact: "2.2.2026122402")],
    targets: [
        .target(name: "CRove"),
        .target(name: "RoveCore", dependencies: ["CRove"]),
        .executableTarget(name: "Rove", dependencies: [
            "RoveCore", .product(name: "GhosttyTerminal", package: "libghostty-spm"),
        ]),
        .testTarget(name: "RoveCoreTests", dependencies: ["RoveCore"]),
        .testTarget(name: "RoveAppTests", dependencies: ["Rove"])
    ]
)
