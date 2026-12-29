// swift-tools-version: 6.2
import PackageDescription

#if os(Windows)
private let grdbDependency: Package.Dependency = .package(path: "../Vendor/GRDB.swift")
private let unrarKitDependency: Package.Dependency = .package(path: "../Vendor/UnrarKit")
#else
private let grdbDependency: Package.Dependency = .package(
    url: "https://github.com/groue/GRDB.swift.git",
    from: "7.12.1"
)
private let unrarKitDependency: Package.Dependency = .package(
    url: "https://github.com/abbeycode/UnrarKit.git",
    branch: "v2.11"
)
#endif

let package = Package(
    name: "MangaReaderKit",
    defaultLocalization: "es",
    platforms: [
        .iOS(.v26)
    ],
    products: [
        .library(name: "Core", targets: ["Core"]),
        .library(name: "Data", targets: ["Data"]),
        .library(name: "Documents", targets: ["Documents"]),
        .library(name: "Auth", targets: ["Auth"]),
        .library(name: "Sync", targets: ["Sync"]),
        .library(name: "AppUI", targets: ["AppUI"])
    ],
    dependencies: [
        grdbDependency,
        .package(
            url: "https://github.com/weichsel/ZIPFoundation.git",
            from: "0.9.21"
        ),
        unrarKitDependency
    ],
    targets: [
        .target(
            name: "Core",
            dependencies: []
        ),
        .target(
            name: "Data",
            dependencies: [
                "Core",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .target(
            name: "Documents",
            dependencies: [
                "Core",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                .product(name: "UnrarKit", package: "UnrarKit")
            ]
        ),
        .target(
            name: "Auth",
            dependencies: ["Core"]
        ),
        .target(
            name: "Sync",
            dependencies: ["Core"]
        ),
        .target(
            name: "AppUI",
            dependencies: [
                "Core",
                "Data",
                "Documents",
                "Auth",
                "Sync",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .testTarget(
            name: "CoreTests",
            dependencies: ["Core"]
        ),
        .testTarget(
            name: "DataTests",
            dependencies: ["Core", "Data"]
        ),
        .testTarget(
            name: "DocumentsTests",
            dependencies: ["Core", "Data", "Documents"]
        )
    ],
    swiftLanguageModes: [.v6]
)
