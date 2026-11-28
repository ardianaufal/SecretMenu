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
        .target(
            name: "MenuBarClientBridge",
            path: "Sources/MenuBarClientBridge",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "SecretMenu",
            dependencies: ["MenuBarClientBridge"],
            path: "Sources/SecretMenu"
        )
    ]
)
