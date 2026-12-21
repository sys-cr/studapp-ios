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
    name: "StudIpCore",
    defaultLocalization: "de",
    platforms: [
        .iOS(.v17),
        .macOS(.v14) // for future macOS build
    ],
    products: [
        .library(
            name: "StudIpCore",
            targets: ["StudIpCore"]
        )
    ],
    targets: [
        .target(
            name: "StudIpCore",
            swiftSettings: [
                // Kept in sync with SWIFT_STRICT_CONCURRENCY = targeted in the
                // Xcode project, so a package builds the same way whether SPM
                // or Xcode drives it.
                .unsafeFlags(["-strict-concurrency=targeted"])
            ]
        ),
        .testTarget(
            name: "StudIpCoreTests",
            dependencies: ["StudIpCore"],
            resources: [
                // JSON:API test fixtures. Real Stud.IP 6.2 responses,
                // deterministic under git. Captured against a local
                // Stud.IP instance.
                .process("JsonApi/Fixtures"),
                // Shared test vectors of the app-connect plugin
                // (contract/test-vectors), copied unchanged so the app checks
                // links and discovery answers exactly like the plugin does.
                .copy("Connect/Contract")
            ]
        )
    ]
)
