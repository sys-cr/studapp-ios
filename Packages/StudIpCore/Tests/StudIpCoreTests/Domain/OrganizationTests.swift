//
//  OrganizationTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests-first (red before implementation).
//
//  Verifies the `Organization` domain struct: the required / optional
//  fields are modeled as Swift-native domain types (URL instead of
//  String, Set<String> instead of List<String>).
//

@testable import StudIpCore
import XCTest

final class OrganizationTests: StudIpTestCase {
    // MARK: - Initialization

    /// An Organization can be created with all required fields and all
    /// values are readable unchanged after init.
    func test_organization_initWithRequiredFields() throws {
        let org = try Organization(
            id: "nord",
            title: "Universität Nordstadt",
            shortTitle: "NORD",
            jsonApiBaseUrl: XCTUnwrap(URL(string: "https://studip.uni-nord.example/jsonapi.php/v1/")),
            oauth2AuthorizeUrl: XCTUnwrap(
                URL(string: "https://studip.uni-nord.example/dispatch.php/api/oauth2/authorize")
            ),
            oauth2TokenUrl: XCTUnwrap(URL(string: "https://studip.uni-nord.example/dispatch.php/api/oauth2/token")),
            oauth2ClientId: "studapp-ios-nord",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["openid", "profile", "email"],
            studipVersion: "6.2.0",
            features: ["courses", "semesters", "users"]
        )

        XCTAssertEqual(org.id, "nord")
        XCTAssertEqual(org.title, "Universität Nordstadt")
        XCTAssertEqual(org.shortTitle, "NORD")
        XCTAssertEqual(org.studipVersion, "6.2.0")

        // Optional fields are nil with the default init.
        XCTAssertNil(org.iconAssetName)
        XCTAssertNil(org.accentColorHex)
        XCTAssertNil(org.supportEmail)
        XCTAssertNil(org.webHomeUrl)
    }

    /// Optional fields can be set explicitly (enterprise theming case).
    func test_organization_initWithOptionalFields() throws {
        let org = try Organization(
            id: "tu-sued",
            title: "Technische Universität Berlin",
            shortTitle: "TU Südstadt",
            jsonApiBaseUrl: XCTUnwrap(URL(string: "https://studip.tu-sued.example/jsonapi.php/v1/")),
            oauth2AuthorizeUrl: XCTUnwrap(
                URL(string: "https://studip.tu-sued.example/dispatch.php/api/oauth2/authorize")
            ),
            oauth2TokenUrl: XCTUnwrap(URL(string: "https://studip.tu-sued.example/dispatch.php/api/oauth2/token")),
            oauth2ClientId: "studapp-ios-tub",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["openid", "profile", "email"],
            studipVersion: "6.2.0",
            features: ["courses", "semesters", "users", "wiki", "forum"],
            iconAssetName: "TUBerlinLogo",
            accentColorHex: "C50E1F",
            supportEmail: "support@studip.tu-sued.example",
            webHomeUrl: XCTUnwrap(URL(string: "https://studip.tu-sued.example/"))
        )

        XCTAssertEqual(org.accentColorHex, "C50E1F")
        XCTAssertEqual(org.supportEmail, "support@studip.tu-sued.example")
    }

    // MARK: - Equatable

    /// Two organizations with identical values are equal.
    func test_organization_equatable() {
        let org1 = self.makeFixtureOrganization()
        let org2 = self.makeFixtureOrganization()
        XCTAssertEqual(org1, org2)
    }

    /// Two organizations with different IDs are not equal.
    func test_organization_differentIdsNotEqual() {
        var org1 = self.makeFixtureOrganization()
        var org2 = self.makeFixtureOrganization()
        org2 = Organization(
            id: "other",
            title: org1.title,
            shortTitle: org1.shortTitle,
            jsonApiBaseUrl: org1.jsonApiBaseUrl,
            oauth2AuthorizeUrl: org1.oauth2AuthorizeUrl,
            oauth2TokenUrl: org1.oauth2TokenUrl,
            oauth2ClientId: org1.oauth2ClientId,
            oauth2RedirectUri: org1.oauth2RedirectUri,
            oauth2Scopes: org1.oauth2Scopes,
            studipVersion: org1.studipVersion,
            features: org1.features
        )
        _ = org1 // keep var-warnings quiet
        XCTAssertNotEqual(org1, org2)
    }

    // MARK: - serverRoot

    // MARK: - Codable

    /// Organization can be serialized + deserialized as JSON
    /// (round-trip test). Required for the org snapshot stored with the
    /// session.
    func test_organization_codableRoundtrip() throws {
        let original = self.makeFixtureOrganization()
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(original)
        let decoded = try decoder.decode(Organization.self, from: data)

        XCTAssertEqual(original, decoded)
    }

    // MARK: - Hashable

    /// Organization is Hashable – two equal organizations have the same hash.
    func test_organization_hashable() {
        let org1 = self.makeFixtureOrganization()
        let org2 = self.makeFixtureOrganization()
        var hasher1 = Hasher()
        var hasher2 = Hasher()
        org1.hash(into: &hasher1)
        org2.hash(into: &hasher2)
        XCTAssertEqual(hasher1.finalize(), hasher2.finalize())
    }

    // MARK: - Capability check

    /// `hasFeature(_:)` returns true for active features, false for inactive ones.
    /// Rationale: capability system driven by `Organization.features`.
    func test_organization_hasFeature() {
        let org = self.makeFixtureOrganization()

        XCTAssertTrue(org.hasFeature("courses"))
        XCTAssertTrue(org.hasFeature("semesters"))
        XCTAssertFalse(org.hasFeature("courseware"))
        XCTAssertFalse(org.hasFeature("blubber"))
    }

    // MARK: - Helpers

    private func makeFixtureOrganization() -> Organization {
        Organization(
            id: "nord",
            title: "Universität Nordstadt",
            shortTitle: "NORD",
            // swiftlint:disable:next force_unwrapping
            jsonApiBaseUrl: URL(string: "https://studip.uni-nord.example/jsonapi.php/v1/")!,
            // swiftlint:disable:next force_unwrapping
            oauth2AuthorizeUrl: URL(string: "https://studip.uni-nord.example/dispatch.php/api/oauth2/authorize")!,
            // swiftlint:disable:next force_unwrapping
            oauth2TokenUrl: URL(string: "https://studip.uni-nord.example/dispatch.php/api/oauth2/token")!,
            oauth2ClientId: "studapp-ios-nord",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["openid", "profile", "email"],
            studipVersion: "6.2.0",
            features: ["courses", "semesters", "news", "events", "folders", "file-refs", "users"]
        )
    }
}
