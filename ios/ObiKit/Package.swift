// swift-tools-version: 6.2
// Obi iOS 客户端的模型、网络、同步、录入与交易库。
// 不依赖任何第三方包；macOS 上 `swift test` 即可跑全部单元测试，不需要模拟器。
import PackageDescription

let package = Package(
    name: "ObiKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "ObiCore", targets: ["ObiCore"]),
        .library(name: "ObiNetwork", targets: ["ObiNetwork"]),
        .library(name: "ObiEntry", targets: ["ObiEntry"]),
        .library(name: "ObiTrade", targets: ["ObiTrade"]),
        .library(name: "ObiSync", targets: ["ObiSync"]),
    ],
    targets: [
        .target(name: "ObiCore"),
        .target(name: "ObiNetwork", dependencies: ["ObiCore"]),
        .target(name: "ObiEntry", dependencies: ["ObiCore", "ObiNetwork"]),
        .target(name: "ObiTrade", dependencies: ["ObiCore", "ObiNetwork"]),
        .target(name: "ObiSync", dependencies: ["ObiCore", "ObiNetwork"]),
        .testTarget(name: "ObiCoreTests", dependencies: ["ObiCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiNetworkTests", dependencies: ["ObiNetwork"]),
        .testTarget(name: "ObiEntryTests", dependencies: ["ObiEntry"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiTradeTests", dependencies: ["ObiTrade", "ObiCore", "ObiNetwork"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiSyncTests", dependencies: ["ObiSync"]),
    ],
    swiftLanguageModes: [.v6]
)
