//
//  SiteMigrationTests.swift
//  StudIpCoreTests / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sessions of the former fixed sites are recognised and lead back to
//  their host; host-based sessions are left alone.
//

@testable import StudIpCore
import XCTest

final class SiteMigrationTests: StudIpTestCase {
    func test_slugIds_areLegacy_hostIdsAreNot() {
        for slug in ["campus", "campus2", "nord", "dev", "login-probe", ""] {
            XCTAssertTrue(SiteMigration.isLegacy(slug), slug)
        }
        for host in ["studip.example.org", "localhost:8032", "127.0.0.1", "example.org/studip", "example.org/a/b"] {
            XCTAssertFalse(SiteMigration.isLegacy(host), host)
        }
    }

    func test_address_comesFromTheStoredSnapshot() throws {
        let remote = try Self.session(orgId: "nord", jsonApi: "https://Studip.Example.org/jsonapi.php/v1/")
        XCTAssertEqual(SiteMigration.address(of: remote, allowLoopback: false)?.authority, "studip.example.org")

        let local = try Self.session(orgId: "dev", jsonApi: "http://localhost:8062/jsonapi.php/v1/")
        XCTAssertEqual(SiteMigration.address(of: local, allowLoopback: true)?.authority, "localhost:8062")
        XCTAssertNil(SiteMigration.address(of: local, allowLoopback: false), "release builds have no local instance")
    }

    func test_address_recoversTheBasePath() throws {
        let below = try Self.session(orgId: "nord", jsonApi: "https://Example.org/studip/jsonapi.php/v1/")
        let address = try XCTUnwrap(SiteMigration.address(of: below, allowLoopback: false))
        XCTAssertEqual(address.basePath, "/studip")
        XCTAssertEqual(address.id, "example.org/studip")
        XCTAssertEqual(
            address.discoveryURL.absoluteString,
            "https://example.org/studip/jsonapi.php/v1/app-connect/discovery"
        )

        let nested = try Self.session(orgId: "dev", jsonApi: "http://localhost:8062/lehre/Stud.IP/jsonapi.php/v1")
        XCTAssertEqual(SiteMigration.address(of: nested, allowLoopback: true)?.id, "localhost:8062/lehre/Stud.IP")

        // A path the connect link could not carry cannot be connected again.
        let broken = try Self.session(orgId: "nord", jsonApi: "https://example.org/stud%20ip/jsonapi.php/v1/")
        XCTAssertNil(SiteMigration.address(of: broken, allowLoopback: false))
    }

    func test_unreadableSnapshot_hasNoAddress() {
        let session = SessionState(orgId: "campus", loggedInAt: Date(), lastForegroundAt: Date(), orgSnapshot: Data())
        XCTAssertNil(SiteMigration.address(of: session, allowLoopback: true))
    }

    private static func session(orgId: String, jsonApi: String) throws -> SessionState {
        let url = try XCTUnwrap(URL(string: jsonApi))
        let organization = Organization(
            id: orgId,
            title: "Old site",
            shortTitle: "",
            jsonApiBaseUrl: url,
            oauth2AuthorizeUrl: url,
            oauth2TokenUrl: url,
            oauth2ClientId: "1",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2.0",
            features: []
        )
        return try SessionState.fresh(from: organization, subClaim: nil)
    }
}
