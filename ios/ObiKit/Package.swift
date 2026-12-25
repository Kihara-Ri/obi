// swift-tools-version: 6.2
// Obi iOS 客户端的模型、网络、同步、录入与交易库。
// 不依赖任何第三方包；macOS 上 `swift test` 即可跑全部单元测试，不需要模拟器。
// ObiKit 模块声明，ObiFlow 对照 web/src/forms/ShipForm.tsx 与 server/routes.py。
import PackageDescription

let package = Package(
    name: "ObiKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "ObiCore", targets: ["ObiCore"]),
        .library(name: "ObiNetwork", targets: ["ObiNetwork"]),
        .library(name: "ObiEntry", targets: ["ObiEntry"]),
        .library(name: "ObiTrade", targets: ["ObiTrade"]),
        .library(name: "ObiFlow", targets: ["ObiFlow"]),
        .library(name: "ObiReserve", targets: ["ObiReserve"]),
        .library(name: "ObiArtist", targets: ["ObiArtist"]),
        .library(name: "ObiShelf", targets: ["ObiShelf"]),
        .library(name: "ObiCatalog", targets: ["ObiCatalog"]),
        .library(name: "ObiLocal", targets: ["ObiLocal"]),
        .library(name: "ObiSync", targets: ["ObiSync"]),
    ],
    targets: [
        .target(name: "ObiCore"),
        .target(name: "ObiNetwork"),
        .target(name: "ObiEntry", dependencies: ["ObiCore", "ObiNetwork"]),
        .target(name: "ObiTrade", dependencies: ["ObiCore", "ObiNetwork"]),
        .target(name: "ObiFlow", dependencies: ["ObiCore", "ObiNetwork"]),
        .target(name: "ObiReserve", dependencies: ["ObiCore"]),
        .target(name: "ObiArtist", dependencies: ["ObiCore", "ObiNetwork"]),
        .target(name: "ObiShelf", dependencies: ["ObiCore"]),
        .target(name: "ObiCatalog", dependencies: ["ObiCore", "ObiEntry", "ObiNetwork"]),
        .target(name: "ObiLocal", dependencies: ["ObiCore", "ObiEntry", "ObiNetwork"]),
        .target(name: "ObiSync", dependencies: ["ObiCore", "ObiNetwork", "ObiLocal"]),
        .testTarget(name: "ObiCoreTests", dependencies: ["ObiCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiNetworkTests", dependencies: ["ObiNetwork"]),
        .testTarget(name: "ObiEntryTests", dependencies: ["ObiEntry"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiTradeTests", dependencies: ["ObiTrade", "ObiCore", "ObiNetwork"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiFlowTests", dependencies: ["ObiFlow", "ObiCore", "ObiNetwork"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiReserveTests", dependencies: ["ObiReserve", "ObiCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiArtistTests", dependencies: ["ObiArtist", "ObiCore", "ObiNetwork"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiShelfTests", dependencies: ["ObiShelf", "ObiCore"]),
        .testTarget(name: "ObiCatalogTests", dependencies: ["ObiCatalog", "ObiCore", "ObiEntry", "ObiNetwork"],
                    resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiLocalTests", dependencies: ["ObiLocal", "ObiCore", "ObiNetwork"], resources: [.copy("Fixtures")]),
        .testTarget(name: "ObiSyncTests", dependencies: ["ObiSync", "ObiLocal"]),
    ],
    swiftLanguageModes: [.v6]
)
