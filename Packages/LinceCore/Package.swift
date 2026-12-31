// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LinceCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "LinceCore",
            targets: ["LinceCore"]
        )
    ],
    targets: [
        .binaryTarget(
            name: "Rime",
            path: "../../Native/librime-ios/Rime.xcframework"
        ),
        .target(
            name: "CDirectRime",
            dependencies: ["Rime"],
            path: "Sources/CDirectRime",
            publicHeadersPath: "include",
            cxxSettings: [
                .define("INPUT_DIAGNOSTICS", to: "0"),
                .define("DIRECT_RIME_HAS_LOG_HANDLER", to: "1"),
                .headerSearchPath("cpp")
            ],
            linkerSettings: [
                .linkedLibrary("c++")
            ]
        ),
        .target(
            name: "LinceCore",
            dependencies: ["CDirectRime"],
            path: "Sources/LinceCore"
        ),
        .testTarget(
            name: "LinceCoreTests",
            dependencies: ["LinceCore"],
            path: "Tests/LinceCoreTests"
        )
    ],
    cxxLanguageStandard: .cxx17
)
