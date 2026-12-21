//
//  OrganizationPersonalizationTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decode tests for the additive org-record personalization fields
//  (`externalLinks`, `mensaProvider`): happy path, absent (graceful),
//  and lossy drop of unknown link types / provider kinds.
//

@testable import StudIpCore
import XCTest

final class OrganizationPersonalizationTests: StudIpTestCase {
    private func decode(_ json: String) throws -> Organization {
        try JSONDecoder().decode(Organization.self, from: Data(json.utf8))
    }

    /// Minimal valid org JSON, with `extra` spliced in before the closing brace.
    private func orgJSON(extra: String) -> String {
        """
        {
          "id":"x","title":"X-Uni","shortTitle":"X",
          "jsonApiBaseUrl":"https://x.example.de/jsonapi.php/v1/",
          "oauth2AuthorizeUrl":"https://x.example.de/a",
          "oauth2TokenUrl":"https://x.example.de/t",
          "oauth2ClientId":"1","oauth2RedirectUri":"de.studapp2.open:/r",
          "oauth2Scopes":["api"],"studipVersion":"6.2.0",
          "features":["courses"]\(extra)
        }
        """
    }

    // MARK: - externalLinks

    func test_org_decode_externalLinks_happy() throws {
        let org = try decode(orgJSON(extra: """
        ,"externalLinks":[
          {"type":"campusManagement","url":"https://x.example.de/cm","label":"Prüfungen"},
          {"type":"homepage","url":"https://x.example.de/"}
        ]
        """))
        XCTAssertEqual(org.externalLinks.map(\.type), [.campusManagement, .homepage])
        XCTAssertEqual(org.externalLinks.first?.label, "Prüfungen")
        XCTAssertNil(org.externalLinks.last?.label)
    }

    func test_org_decode_externalLinks_empty_whenAbsent() throws {
        let org = try decode(orgJSON(extra: ""))
        XCTAssertTrue(org.externalLinks.isEmpty)
        XCTAssertNil(org.mensaProvider)
    }

    func test_org_decode_externalLinks_dropsUnknownType() throws {
        let org = try decode(orgJSON(extra: """
        ,"externalLinks":[
          {"type":"quantumPortal","url":"https://x.example.de/q"},
          {"type":"library","url":"https://x.example.de/bib"},
          {"type":"homepage","url":"https://x.example.de/"}
        ]
        """))
        // Unknown `type` dropped at decode time; known types kept. (URL safety
        // is enforced later by ExternalLinkSanitizer, not by the decoder.)
        XCTAssertEqual(org.externalLinks.map(\.type), [.library, .homepage])
    }

    // MARK: - mensaProvider

    func test_org_decode_mensaProvider_openmensa() throws {
        let org = try decode(orgJSON(extra: """
        ,"mensaProvider":{"kind":"openmensa","canteenIds":[6,7,8]}
        """))
        XCTAssertEqual(org.mensaProvider?.kind, .openmensa)
        XCTAssertEqual(org.mensaProvider?.canteenIds, [6, 7, 8])
        XCTAssertTrue(org.mensaProvider?.hasStructuredFeed ?? false)
    }

    func test_org_decode_mensaProvider_link() throws {
        let org = try decode(orgJSON(extra: """
        ,"mensaProvider":{"kind":"link","url":"https://x.example.de/mensa"}
        """))
        XCTAssertEqual(org.mensaProvider?.kind, .link)
        XCTAssertEqual(org.mensaProvider?.url, URL.assert("https://x.example.de/mensa"))
        XCTAssertTrue(org.mensaProvider?.isPresentable ?? false)
    }

    func test_org_decode_mensaProvider_none() throws {
        let org = try decode(orgJSON(extra: """
        ,"mensaProvider":{"kind":"none"}
        """))
        XCTAssertEqual(org.mensaProvider?.kind, MensaProvider.Kind.none)
        XCTAssertFalse(org.mensaProvider?.isPresentable ?? true)
    }

    func test_org_decode_mensaProvider_unknownKind_degradesToNone() throws {
        let org = try decode(orgJSON(extra: """
        ,"mensaProvider":{"kind":"hologram","canteenIds":[1]}
        """))
        XCTAssertEqual(org.mensaProvider?.kind, MensaProvider.Kind.none)
        XCTAssertFalse(org.mensaProvider?.isPresentable ?? true)
    }

    func test_org_decode_mensaProvider_missing_isNil() throws {
        let org = try decode(orgJSON(extra: ""))
        XCTAssertNil(org.mensaProvider)
    }

    // MARK: - Round-trip (encode → decode keeps the new fields)

    func test_org_roundTrip_preservesPersonalization() throws {
        let original = Organization(
            id: "x", title: "X", shortTitle: "X",
            jsonApiBaseUrl: URL.assert("https://x.example.de/jsonapi.php/v1/"),
            oauth2AuthorizeUrl: URL.assert("https://x.example.de/a"),
            oauth2TokenUrl: URL.assert("https://x.example.de/t"),
            oauth2ClientId: "1", oauth2RedirectUri: "de.studapp2.open:/r",
            oauth2Scopes: ["api"], studipVersion: "6.2.0",
            features: ["courses"],
            externalLinks: [ExternalLink(type: .homepage, url: URL.assert("https://x.example.de/"))],
            mensaProvider: MensaProvider(kind: .openmensa, canteenIds: [6])
        )
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Organization.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}
