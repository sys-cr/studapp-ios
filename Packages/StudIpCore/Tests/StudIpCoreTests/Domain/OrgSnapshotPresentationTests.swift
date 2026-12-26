//
//  OrgSnapshotPresentationTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for the pure "Meine Hochschule" presentation resolution extracted
//  from the tab-shell view: link sanitization against the org host + mensa-link
//  suppression when a structured provider takes precedence.
//

@testable import StudIpCore
import XCTest

final class OrgSnapshotPresentationTests: StudIpTestCase {
    private func decode(_ json: String) throws -> Organization {
        try JSONDecoder().decode(Organization.self, from: Data(json.utf8))
    }

    /// Minimal valid org JSON (host `x.example.de`) with `extra` spliced in.
    private func orgJSON(features: [String] = ["courses", "mensa"], extra: String) -> String {
        """
        {
          "id":"x","title":"X-Uni","shortTitle":"X",
          "jsonApiBaseUrl":"https://x.example.de/jsonapi.php/v1/",
          "oauth2AuthorizeUrl":"https://x.example.de/a",
          "oauth2TokenUrl":"https://x.example.de/t",
          "oauth2ClientId":"1","oauth2RedirectUri":"de.studapp2.open:/r",
          "oauth2Scopes":["api"],"studipVersion":"6.2.0",
          "features":\(features.description)\(extra)
        }
        """
    }

    func test_suppressesMensaLink_whenPresentableProviderSet() throws {
        let org = try decode(orgJSON(extra: """
        ,"externalLinks":[
          {"type":"mensa","url":"https://x.example.de/mensa"},
          {"type":"homepage","url":"https://x.example.de/"}
        ],"mensaProvider":{"kind":"openmensa","canteenIds":[6]}
        """))

        let presentation = OrgSnapshotPresentation.resolve(from: org)

        // The structured provider takes precedence → the raw mensa link is
        // suppressed, the homepage survives.
        XCTAssertEqual(presentation.hochschulLinks.map(\.type), [.homepage])
        XCTAssertEqual(presentation.mensaProvider?.kind, .openmensa)
    }

    func test_keepsMensaLink_whenTheFeatureIsOff() throws {
        let org = try decode(orgJSON(features: ["courses"], extra: """
        ,"externalLinks":[{"type":"mensa","url":"https://x.example.de/mensa"}],
        "mensaProvider":{"kind":"openmensa","canteenIds":[6]}
        """))

        let presentation = OrgSnapshotPresentation.resolve(from: org)

        XCTAssertEqual(presentation.hochschulLinks.map(\.type), [.mensa])
        XCTAssertNil(presentation.mensaProvider)
    }

    func test_keepsMensaLink_whenProviderNotPresentable() throws {
        let org = try decode(orgJSON(extra: """
        ,"externalLinks":[
          {"type":"mensa","url":"https://x.example.de/mensa"},
          {"type":"homepage","url":"https://x.example.de/"}
        ],"mensaProvider":{"kind":"none"}
        """))

        let presentation = OrgSnapshotPresentation.resolve(from: org)

        // `none` is not presentable → no suppression, the mensa link stays.
        XCTAssertEqual(presentation.hochschulLinks.map(\.type), [.mensa, .homepage])
    }

    func test_dropsLinkFromForeignHost() throws {
        let org = try decode(orgJSON(extra: """
        ,"externalLinks":[
          {"type":"homepage","url":"https://x.example.de/"},
          {"type":"library","url":"https://evil.example.org/bib"}
        ]
        """))

        let presentation = OrgSnapshotPresentation.resolve(from: org)

        // The foreign-host link is dropped by the sanitizer; the own-host one stays.
        XCTAssertEqual(presentation.hochschulLinks.map(\.type), [.homepage])
    }

    func test_passesThroughMensaProvider_andEmptyLinks() throws {
        let org = try decode(orgJSON(extra: """
        ,"mensaProvider":{"kind":"link","url":"https://x.example.de/mensa"}
        """))

        let presentation = OrgSnapshotPresentation.resolve(from: org)

        XCTAssertTrue(presentation.hochschulLinks.isEmpty)
        XCTAssertEqual(presentation.mensaProvider?.kind, .link)
    }

    func test_surfacesSupportEmail_whenUsable() throws {
        let org = try decode(orgJSON(extra: #","supportEmail":"elearning@x.example.de""#))

        XCTAssertEqual(
            OrgSnapshotPresentation.resolve(from: org).supportEmail,
            "elearning@x.example.de"
        )
    }

    func test_dropsSupportEmail_whenAbsentOrUnusable() throws {
        XCTAssertNil(try OrgSnapshotPresentation.resolve(from: self.decode(self.orgJSON(extra: ""))).supportEmail)

        let injected = try decode(orgJSON(extra: #","supportEmail":"help@x.de?bcc=a@evil.example""#))
        XCTAssertNil(OrgSnapshotPresentation.resolve(from: injected).supportEmail)
    }

    // MARK: - Institution privacy policy

    func test_privacyPolicyLink_goesToPrivacyScreen_notToLinkList() throws {
        let org = try decode(orgJSON(extra: """
        ,"externalLinks":[
          {"type":"homepage","url":"https://x.example.de/"},
          {"type":"privacyPolicy","url":"https://x.example.de/datenschutz"}
        ]
        """))
        let presentation = OrgSnapshotPresentation.resolve(from: org)
        XCTAssertEqual(presentation.privacyPolicyURL?.absoluteString, "https://x.example.de/datenschutz")
        XCTAssertEqual(presentation.hochschulLinks.map(\.type), [.homepage])
    }

    func test_noPrivacyPolicyLink_hidesIt() throws {
        let org = try decode(orgJSON(extra: """
        ,"externalLinks":[{"type":"homepage","url":"https://x.example.de/"}]
        """))
        XCTAssertNil(OrgSnapshotPresentation.resolve(from: org).privacyPolicyURL)
    }

    func test_privacyPolicyLink_fromForeignHostOrPlainHttp_isDropped() throws {
        let org = try decode(orgJSON(extra: """
        ,"externalLinks":[
          {"type":"privacyPolicy","url":"https://evil.example.com/datenschutz"},
          {"type":"privacyPolicy","url":"http://x.example.de/datenschutz"}
        ]
        """))
        XCTAssertNil(OrgSnapshotPresentation.resolve(from: org).privacyPolicyURL)
    }
}
