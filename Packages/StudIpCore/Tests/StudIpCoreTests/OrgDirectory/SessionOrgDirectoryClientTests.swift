//
//  SessionOrgDirectoryClientTests.swift
//  StudIpCoreTests / OrgDirectory
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The only organisation the app knows is the one of the signed-in session.
//

@testable import StudIpCore
import XCTest

final class SessionOrgDirectoryClientTests: StudIpTestCase {
    func test_signedOut_knowsNoOrganization() async throws {
        let client = SessionOrgDirectoryClient(sessions: StoredSession(nil))
        let organizations = try await client.fetchOrganizations()
        XCTAssertTrue(organizations.isEmpty)
    }

    func test_signedIn_knowsTheSessionsOrganization() async throws {
        let organization = Self.organization(token: "https://studip.example.org/jsonapi.php/v1/app-connect/token")
        let client = try SessionOrgDirectoryClient(sessions: StoredSession(.fresh(from: organization, subClaim: nil)))
        let organizations = try await client.fetchOrganizations()
        XCTAssertEqual(organizations, [organization])
    }

    func test_snapshotWithEndpointsOnTwoOrigins_isNotOffered() async throws {
        let organization = Self.organization(token: "https://evil.example.net/token")
        let client = try SessionOrgDirectoryClient(sessions: StoredSession(.fresh(from: organization, subClaim: nil)))
        let organizations = try await client.fetchOrganizations()
        XCTAssertTrue(organizations.isEmpty)
    }

    private static func organization(token: String) -> Organization {
        Organization(
            id: "studip.example.org",
            title: "Musterstadt",
            shortTitle: "",
            jsonApiBaseUrl: URL.assert("https://studip.example.org/jsonapi.php/v1/"),
            oauth2AuthorizeUrl: URL.assert("https://studip.example.org/dispatch.php/api/oauth2/authorize"),
            oauth2TokenUrl: URL.assert(token),
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.3",
            features: []
        )
    }
}

private actor StoredSession: SessionStateRepository {
    private var session: SessionState?

    init(_ session: SessionState?) {
        self.session = session
    }

    func loadCurrentSession() async throws -> SessionState? {
        self.session
    }

    func save(_ state: SessionState) async throws {
        self.session = state
    }

    func updateLastForegroundAt(_: Date) async throws {}
    func updateLastBackgroundedAt(_: Date) async throws {}
    func updateLastSessionDidShowHomeAt(_: Date) async throws {}

    func clearCurrentSession() async throws {
        self.session = nil
    }
}
