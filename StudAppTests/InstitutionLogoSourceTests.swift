//
//  InstitutionLogoSourceTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The institution's logo from the discovery is loaded only from the
//  instance's own host.
//

@testable import StudApp
import StudIpCore
import XCTest

final class InstitutionLogoSourceTests: XCTestCase {
    // MARK: - Logo

    func test_logoSource_isTheInstanceHost() throws {
        let source = try XCTUnwrap(InstitutionLogoSource(organization: Self.organization(
            logo: URL(string: "https://cdn.example.org/logo.png")
        )))
        XCTAssertEqual(source.url.host, "cdn.example.org")
        XCTAssertEqual(source.allowedHost, "studip.example.org", "the loader refuses every other host")
    }

    func test_noLogo_keepsTheSymbol() {
        XCTAssertNil(InstitutionLogoSource(organization: Self.organization(logo: nil)))
    }

    private static func organization(logo: URL?) -> Organization {
        // swiftlint:disable force_unwrapping
        Organization(
            id: "studip.example.org",
            title: "Universität Musterstadt",
            shortTitle: "UMS",
            jsonApiBaseUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://studip.example.org/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2",
            features: [],
            logoUrl: logo
        )
        // swiftlint:enable force_unwrapping
    }
}
