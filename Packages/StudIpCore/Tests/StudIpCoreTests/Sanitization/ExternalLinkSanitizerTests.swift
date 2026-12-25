//
//  ExternalLinkSanitizerTests.swift
//  StudIpCoreTests / Sanitization
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Edge-validation tests for maintainer-curated external URLs.
//

@testable import StudIpCore
import XCTest

final class ExternalLinkSanitizerTests: StudIpTestCase {
    private let orgHost = "studip.uni-nord.example"

    // MARK: - Org-domain allowlist

    func test_linkSanitizer_acceptsHttpsOrgDomain() {
        let url = URL.assert("https://studip.uni-nord.example/dispatch.php/my_courses")
        XCTAssertTrue(ExternalLinkSanitizer.isAllowed(url, forOrgHost: self.orgHost))
    }

    func test_linkSanitizer_acceptsHttpsSiblingSubdomain() {
        // Campus management on a sibling host – same registrable domain.
        let url = URL.assert("https://qis.uni-nord.example/qisserver")
        XCTAssertTrue(ExternalLinkSanitizer.isAllowed(url, forOrgHost: self.orgHost))
    }

    func test_linkSanitizer_rejectsHttp() {
        let url = URL.assert("http://studip.uni-nord.example/")
        XCTAssertFalse(ExternalLinkSanitizer.isAllowed(url, forOrgHost: self.orgHost))
        XCTAssertFalse(ExternalLinkSanitizer.isSafe(url))
    }

    func test_linkSanitizer_rejectsForeignDomain() {
        let url = URL.assert("https://phishing.example.com/login")
        XCTAssertFalse(ExternalLinkSanitizer.isAllowed(url, forOrgHost: self.orgHost))
    }

    func test_linkSanitizer_rejectsEmbeddedCredentials() {
        // Credentials in the URL would leak / mislead – rejected at both levels.
        let url = URL.assert("https://user:secret@studip.uni-nord.example/")
        XCTAssertFalse(ExternalLinkSanitizer.isAllowed(url, forOrgHost: self.orgHost))
        XCTAssertFalse(ExternalLinkSanitizer.isSafe(url))
    }

    // MARK: - Base safety (mensa link to a foreign Studierendenwerk page)

    func test_linkSanitizer_isSafe_allowsForeignHttpsForMensaLink() {
        let url = URL.assert("https://www.studierendenwerk.example.org/mensa")
        // A mensa link target legitimately lives on a foreign domain.
        XCTAssertTrue(ExternalLinkSanitizer.isSafe(url))
        XCTAssertFalse(ExternalLinkSanitizer.isAllowed(url, forOrgHost: self.orgHost))
    }

    func test_linkSanitizer_isSafe_rejectsHttpAndCredentials() {
        XCTAssertFalse(ExternalLinkSanitizer.isSafe(URL.assert("http://studierendenwerk.example.org/")))
        XCTAssertFalse(ExternalLinkSanitizer.isSafe(URL.assert("https://u:p@studierendenwerk.example.org/")))
    }

    // MARK: - Filtering + mensa suppression

    func test_allowedLinks_dropsForeign_keepsOrgDomain() {
        let links = [
            ExternalLink(type: .homepage, url: URL.assert("https://uni-nord.example/")),
            ExternalLink(type: .other, url: URL.assert("https://evil.example.com/"))
        ]
        let result = ExternalLinkSanitizer.allowedLinks(links, forOrgHost: self.orgHost, suppressMensa: false)
        XCTAssertEqual(result.map(\.type), [.homepage])
    }

    func test_allowedLinks_suppressesMensaWhenRequested() {
        let links = [
            ExternalLink(type: .mensa, url: URL.assert("https://uni-nord.example/mensa")),
            ExternalLink(type: .homepage, url: URL.assert("https://uni-nord.example/"))
        ]
        let suppressed = ExternalLinkSanitizer.allowedLinks(links, forOrgHost: self.orgHost, suppressMensa: true)
        XCTAssertEqual(suppressed.map(\.type), [.homepage])
        let kept = ExternalLinkSanitizer.allowedLinks(links, forOrgHost: self.orgHost, suppressMensa: false)
        XCTAssertEqual(Set(kept.map(\.type)), [.mensa, .homepage])
    }
}
