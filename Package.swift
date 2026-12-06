// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Conv",
    platforms: [.macOS("27.0")],
    products: [
        .executable(name: "Conv", targets: ["Conv"]),
        .library(name: "ConvCore", targets: ["ConvCore"]),
    ],
    targets: [
        .target(
            name: "ConvCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "Conv",
            dependencies: ["ConvCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ConvCoreTests",
            dependencies: ["ConvCore"],
            swiftSettings: [
                .swiftLanguageMode(.v5),
                // CLT 把 Testing 的宏插件放在 plugins/testing/ 子目录，SwiftPM 默认不加载
                .unsafeFlags([
                    "-load-plugin-library",
                    "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib",
                ]),
            ]
        ),
    ]
)
