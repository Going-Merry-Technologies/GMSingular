// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "GMSingular",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "GMSingular",
            targets: ["GMSingular"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/singular-labs/Singular-iOS-SDK",
            .upToNextMajor(from: "12.9.0")
        ),
        .package(
            url: "https://github.com/auth0/SimpleKeychain",
            .upToNextMajor(from: "1.3.0")
        )
    ],
    targets: [
        .target(
            name: "GMSingular",
            dependencies: [
                .product(
                    name: "Singular",          // matches product name in their manifest
                    package: "Singular-iOS-SDK" // matches the repo folder name as resolved by Xcode
                ),
                .product(
                    name: "SimpleKeychain",
                    package: "SimpleKeychain"
                )
            ],
            linkerSettings: [
                .unsafeFlags(["-weak_framework", "AdServices"], .when(platforms: [.iOS]))
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
