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
        // The user's "Do Not Sell or Share" choice, on its own so an app can gate
        // Meta and ad SDKs on it without importing the attribution SDK.
        .library(
            name: "GMPrivacy",
            targets: ["GMPrivacy"]
        ),
        // The Meta SDK as a privacy participant (start after ATT, mute on opt-out).
        // Separate so apps without Meta do not link the Facebook SDK.
        .library(
            name: "GMPrivacyMeta",
            targets: ["GMPrivacyMeta"]
        ),
        // Firebase Analytics as a privacy participant (allow_personalized_ads).
        // Separate for the same reason: only apps with Firebase link it.
        .library(
            name: "GMPrivacyFirebase",
            targets: ["GMPrivacyFirebase"]
        ),
        // The Botsi AI pricing calls. Separate so only apps with Botsi include it.
        .library(
            name: "GMBotsi",
            targets: ["GMBotsi"]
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
        ),
        // Wide range on purpose: the apps are on different Facebook SDK majors.
        .package(
            url: "https://github.com/facebook/facebook-ios-sdk",
            "17.0.0"..<"20.0.0"
        ),
        // Wide range on purpose: the apps are on Firebase 10 to 12.
        .package(
            url: "https://github.com/firebase/firebase-ios-sdk",
            "10.0.0"..<"14.0.0"
        )
    ],
    targets: [
        .target(
            name: "GMPrivacy"
        ),
        .target(
            name: "GMBotsi"
        ),
        .target(
            name: "GMPrivacyMeta",
            dependencies: [
                "GMPrivacy",
                .product(
                    name: "FacebookCore",
                    package: "facebook-ios-sdk"
                )
            ]
        ),
        .target(
            name: "GMPrivacyFirebase",
            dependencies: [
                "GMPrivacy",
                .product(
                    name: "FirebaseAnalytics",
                    package: "firebase-ios-sdk"
                )
            ]
        ),
        .target(
            name: "GMSingular",
            dependencies: [
                "GMPrivacy",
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
                // System libraries the Singular binary needs; its manifest does not declare them.
                .linkedLibrary("sqlite3"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("StoreKit"),
                .linkedFramework("AdSupport"),
                .linkedFramework("AppTrackingTransparency"),
                .linkedFramework("Security"),
                .linkedFramework("WebKit"),
                .unsafeFlags(["-weak_framework", "AdServices"], .when(platforms: [.iOS]))
            ]
        ),
        .testTarget(
            name: "GMPrivacyTests",
            dependencies: ["GMPrivacy"]
        ),
        .testTarget(
            name: "GMSingularTests",
            dependencies: ["GMSingular", "GMPrivacy"]
        ),
        .testTarget(
            name: "GMBotsiTests",
            dependencies: ["GMBotsi"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
