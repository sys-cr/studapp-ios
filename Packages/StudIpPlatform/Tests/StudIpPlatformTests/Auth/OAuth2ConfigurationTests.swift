//
//  OAuth2ConfigurationTests.swift
//  StudIpPlatformTests / Auth
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for `OAuth2Configuration`.
//
//  Verifies mapping from StudIpCore/Organization onto an OAuth2
//  configuration. This is the bridge layer between domain (Organization)
//  and auth layer – auth code should not have to touch `Organization`
//  directly.
//

import StudIpCore
@testable import StudIpPlatform
import XCTest

final class OAuth2ConfigurationTests: XCTestCase {
    // MARK: - Mapping from Organization

    /// An `Organization` maps correctly to an `OAuth2Configuration`.
    func test_configuration_initFromOrganization() throws {
        let org = self.makeFixtureOrganization()
        let config = try OAuth2Configuration(organization: org)

        XCTAssertEqual(config.authorizeUrl, org.oauth2AuthorizeUrl)
        XCTAssertEqual(config.tokenUrl, org.oauth2TokenUrl)
        XCTAssertEqual(config.clientId, org.oauth2ClientId)
        XCTAssertEqual(config.scopes, org.oauth2Scopes)
        XCTAssertEqual(config.organizationId, org.id)
    }

    /// A revocation endpoint the site's discovery announced reaches the
    /// configuration, so logout can revoke; without one there is none.
    func test_configuration_carriesTheRevocationEndpointOfTheOrganization() throws {
        XCTAssertNil(try OAuth2Configuration(organization: self.makeFixtureOrganization()).revocationUrl)

        let endpoint = try XCTUnwrap(URL(string: "https://studip.uni-nord.example/jsonapi.php/v1/app-connect/revoke"))
        let config = try OAuth2Configuration(organization: self.makeFixtureOrganization(revocation: endpoint))
        XCTAssertEqual(config.revocationUrl, endpoint)
    }

    /// An insecure revocation endpoint ends the configuration like any
    /// other insecure endpoint.
    func test_configuration_refusesAnInsecureRevocationEndpoint() throws {
        let endpoint = try XCTUnwrap(URL(string: "http://studip.uni-nord.example/revoke"))
        XCTAssertThrowsError(try OAuth2Configuration(organization: self.makeFixtureOrganization(revocation: endpoint)))
    }

    /// The redirect URI is parsed as a URL – the string format from Organization
    /// must be valid (constraint of the org directory, not a mapping error).
    func test_configuration_redirectUriIsParsedToURL() throws {
        let org = self.makeFixtureOrganization()
        let config = try OAuth2Configuration(organization: org)

        XCTAssertEqual(config.redirectUri.absoluteString, org.oauth2RedirectUri)
        XCTAssertEqual(config.redirectUri.scheme, "de.studapp2.open")
    }

    // MARK: - Equatable

    /// Configs from identical Organizations are equal.
    func test_configuration_equatable() throws {
        let org1 = self.makeFixtureOrganization()
        let org2 = self.makeFixtureOrganization()
        XCTAssertEqual(
            try OAuth2Configuration(organization: org1),
            try OAuth2Configuration(organization: org2)
        )
    }

    // MARK: - Scheme guard (defense-in-depth)

    /// HTTPS endpoints construct without tripping the scheme guard.
    func test_configuration_acceptsHttpsEndpoints() throws {
        let config = try OAuth2Configuration(
            organizationId: "nord",
            // swiftlint:disable force_unwrapping
            authorizeUrl: XCTUnwrap(URL(string: "https://studip.uni-nord.example/authorize")),
            tokenUrl: XCTUnwrap(URL(string: "https://studip.uni-nord.example/token")),
            revocationUrl: XCTUnwrap(URL(string: "https://studip.uni-nord.example/revoke")),
            clientId: "c",
            redirectUri: XCTUnwrap(URL(string: "de.studapp2.open:/oauth2/callback")),
            // swiftlint:enable force_unwrapping
            scopes: ["openid"]
        )
        XCTAssertEqual(config.authorizeUrl.scheme, "https")
    }

    /// Plain HTTP is tolerated only for a local Stud.IP
    /// (`localhost`), so development keeps working.
    func test_configuration_acceptsHttpForLoopbackOnly() throws {
        let config = try OAuth2Configuration(
            organizationId: "dev",
            // swiftlint:disable force_unwrapping
            authorizeUrl: XCTUnwrap(URL(string: "http://localhost:8062/authorize")),
            tokenUrl: XCTUnwrap(URL(string: "http://localhost:8062/token")),
            clientId: "c",
            redirectUri: XCTUnwrap(URL(string: "de.studapp2.open:/oauth2/callback")),
            // swiftlint:enable force_unwrapping
            scopes: ["openid"]
        )
        XCTAssertEqual(config.tokenUrl.host, "localhost")
    }

    // MARK: - Bad site data ends the sign-in, it does not end the process

    /// Every value comes from the site's own discovery answer, so an endpoint
    /// with an insecure scheme is bad input: it throws instead of tripping a
    /// precondition.
    func test_insecureEndpoint_throwsInsteadOfCrashing() throws {
        let org = try self.makeFixtureOrganization(
            // swiftlint:disable:next force_unwrapping
            authorize: XCTUnwrap(URL(string: "http://studip.example.de/dispatch.php/api/oauth2/authorize"))
        )
        XCTAssertThrowsError(try OAuth2Configuration(organization: org)) { error in
            guard case let AuthError.invalidConfiguration(reason) = error else {
                return XCTFail("expected invalidConfiguration, got \(error)")
            }
            XCTAssertTrue(reason.contains("authorizeUrl"), reason)
        }
    }

    /// A redirect URI without a scheme is the same kind of bad input: it
    /// parses as a relative URL, which no callback can ever match.
    func test_redirectUriWithoutScheme_throwsInsteadOfCrashing() throws {
        let org = self.makeFixtureOrganization(redirect: "no callback here")
        XCTAssertThrowsError(try OAuth2Configuration(organization: org)) { error in
            guard case let AuthError.invalidConfiguration(reason) = error else {
                return XCTFail("expected invalidConfiguration, got \(error)")
            }
            XCTAssertTrue(reason.contains("oauth2RedirectUri"), reason)
        }
    }

    // MARK: - Helpers

    private func makeFixtureOrganization(
        // swiftlint:disable force_unwrapping
        authorize: URL = URL(string: "https://studip.uni-nord.example/dispatch.php/api/oauth2/authorize")!,
        redirect: String = "de.studapp2.open:/oauth2/callback",
        revocation: URL? = nil
    ) -> Organization {
        Organization(
            id: "nord",
            title: "Universität Nordstadt",
            shortTitle: "NORD",
            jsonApiBaseUrl: URL(string: "https://studip.uni-nord.example/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: authorize,
            oauth2TokenUrl: URL(string: "https://studip.uni-nord.example/dispatch.php/api/oauth2/token")!,
            // swiftlint:enable force_unwrapping
            oauth2ClientId: "studapp-ios-nord",
            oauth2RedirectUri: redirect,
            oauth2Scopes: ["openid", "profile", "email"],
            studipVersion: "6.2.0",
            features: ["courses", "users"],
            oauth2RevocationUrl: revocation
        )
    }
}
