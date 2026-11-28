// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SecretMenu",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "SecretMenu", targets: ["SecretMenu"])
    ],
    targets: [
        .executableTarget(
            name: "SecretMenu",
            path: "Sources/SecretMenu"
        )
    ]
)
