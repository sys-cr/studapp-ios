// swift-tools-version:5.9
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Strict concurrency `targeted`, matching SWIFT_STRICT_CONCURRENCY in the
// Xcode project so SPM and Xcode build this package identically.
//
import PackageDescription

let package = Package(
    name: "StudIpUI",
    defaultLocalization: "de",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "StudIpUI",
            targets: ["StudIpUI"]
        )
    ],
    dependencies: [
        .package(path: "../StudIpCore")
    ],
    targets: [
        .target(
            name: "StudIpUI",
            dependencies: ["StudIpCore"],
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                // Kept in sync with SWIFT_STRICT_CONCURRENCY = targeted in the
                // Xcode project, so a package builds the same way whether SPM
                // or Xcode drives it.
                .unsafeFlags(["-strict-concurrency=targeted"])
            ]
        ),
        .testTarget(
            name: "StudIpUITests",
            dependencies: ["StudIpUI"]
        )
    ]
)
