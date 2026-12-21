// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// StudIpPlatform – iOS-only platform integrations, consolidates the former
// packages `StudIpAuth`, `StudIpPersistence`, `StudIpSync`.
// Imports only `StudIpCore` as the platform-neutral domain layer +
// AppAuth-iOS for OAuth2.
//
// Sub-modules per subfolder under `Sources/StudIpPlatform/`:
//   Auth/        OAuth2 + Keychain (AppAuth-iOS wrapper)
//   Persistence/ Core Data stack + repository implementations
//   Sync/        BGAppRefreshTask + notification pipeline
//
// Strict concurrency `targeted`, matching SWIFT_STRICT_CONCURRENCY in the
// Xcode project.

import PackageDescription

let package = Package(
    name: "StudIpPlatform",
    defaultLocalization: "de",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "StudIpPlatform",
            targets: ["StudIpPlatform"]
        )
    ],
    dependencies: [
        .package(path: "../StudIpCore"),
        // AppAuth-iOS for OAuth2. Pinned to the 2.0.x line so a minor or
        // major upstream bump is gated through review rather than picked
        // up automatically (supply-chain hygiene).
        .package(
            url: "https://github.com/openid/AppAuth-iOS.git",
            .upToNextMinor(from: "3.1.0")
        )
    ],
    targets: [
        .target(
            name: "StudIpPlatform",
            dependencies: [
                "StudIpCore",
                .product(name: "AppAuth", package: "AppAuth-iOS")
            ],
            resources: [
                // Core Data schema v1. SPM invokes `momc` at build time to
                // compile `.xcdatamodeld` → `.momd`; locate at runtime via
                // `Bundle.module.url(forResource:withExtension:)`.
                .process("Persistence/Resources/StudApp.xcdatamodeld")
            ],
            swiftSettings: [
                // Kept in sync with SWIFT_STRICT_CONCURRENCY = targeted in the
                // Xcode project, so a package builds the same way whether SPM
                // or Xcode drives it.
                .unsafeFlags(["-strict-concurrency=targeted"])
            ]
        ),
        .testTarget(
            name: "StudIpPlatformTests",
            dependencies: ["StudIpPlatform"],
            // Real answers of a Stud.IP instance, recorded unchanged.
            resources: [.copy("Auth/ServerResponses")]
        )
    ]
)
