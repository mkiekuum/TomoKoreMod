// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TomoKoreMod",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "TomoKoreMod", targets: ["TomoKoreMod"])
    ],
    targets: [
        .executableTarget(
            name: "TomoKoreMod",
            resources: [
                .copy("Resources")
            ]
        )
    ]
)