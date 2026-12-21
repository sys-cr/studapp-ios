//
//  SessionStateTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class SessionStateTests: StudIpTestCase {
    private func org(canteens: [Int], webHome: String = "https://x.example.de/") -> Organization {
        Organization(
            id: "x", title: "X", shortTitle: "X",
            jsonApiBaseUrl: .assert("https://x.example.de/jsonapi.php/v1/"),
            oauth2AuthorizeUrl: .assert("https://x.example.de/a"),
            oauth2TokenUrl: .assert("https://x.example.de/t"),
            oauth2ClientId: "1", oauth2RedirectUri: "de.studapp2.open:/r",
            oauth2Scopes: ["api"], studipVersion: "6.2.0",
            features: ["courses"],
            webHomeUrl: .assert(webHome),
            mensaProvider: MensaProvider(kind: .openmensa, canteenIds: canteens)
        )
    }

    func test_withUpdatedOrgSnapshot_swapsSnapshot_keepsLifecycleFields() throws {
        let loginDate = Date(timeIntervalSince1970: 1_000)
        let foreground = Date(timeIntervalSince1970: 2_000)
        let original = try SessionState.fresh(from: self.org(canteens: [6, 7, 8]), subClaim: "sub-1", now: loginDate)
        // Simulate lifecycle progress the refresh must preserve.
        var session = original
        session.lastForegroundAt = foreground

        let refreshed = self.org(canteens: [6, 7, 8, 9, 10, 11])
        let updated = try session.withUpdatedOrgSnapshot(refreshed)

        // The updated snapshot carries the richer canteen list …
        XCTAssertEqual(updated.decodeOrgSnapshot()?.mensaProvider?.canteenIds, [6, 7, 8, 9, 10, 11])
        // … while every lifecycle field is preserved.
        XCTAssertEqual(updated.orgId, "x")
        XCTAssertEqual(updated.subClaim, "sub-1")
        XCTAssertEqual(updated.loggedInAt, loginDate)
        XCTAssertEqual(updated.lastForegroundAt, foreground)
    }

    func test_withUpdatedOrgSnapshot_roundTripsOrganization() throws {
        let session = try SessionState.fresh(
            from: self.org(canteens: [6]),
            subClaim: nil,
            now: Date(timeIntervalSince1970: 0)
        )
        let refreshed = self.org(canteens: [1, 2], webHome: "https://y.example.de/")
        let updated = try session.withUpdatedOrgSnapshot(refreshed)
        XCTAssertEqual(updated.decodeOrgSnapshot(), refreshed)
    }
}
