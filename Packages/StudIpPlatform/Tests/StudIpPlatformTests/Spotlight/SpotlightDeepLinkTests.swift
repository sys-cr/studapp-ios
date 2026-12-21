//
//  SpotlightDeepLinkTests.swift
//  StudIpPlatformTests / Spotlight
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pure-value tests for the Spotlight deep-link identifier scheme.
//  The indexer itself talks to the system's Spotlight – exercising it
//  on the CI machine would alter the host's Spotlight index. We only
//  test the value type here (clearing: `SpotlightIndexerClearingTests`).
//

@testable import StudIpPlatform
import XCTest

final class SpotlightDeepLinkTests: XCTestCase {
    // MARK: - Round-trip

    func test_courseIdentifier_roundTrips() {
        let original = SpotlightDeepLink(category: .course, id: "abc123")
        let parsed = SpotlightDeepLink.parse(original.identifier)
        XCTAssertEqual(parsed, original)
    }

    func test_announcementIdentifier_roundTrips() {
        let original = SpotlightDeepLink(category: .announcement, id: "news-42")
        let parsed = SpotlightDeepLink.parse(original.identifier)
        XCTAssertEqual(parsed, original)
    }

    func test_fileIdentifier_roundTrips() {
        let original = SpotlightDeepLink(category: .file, id: "file-uuid-1")
        let parsed = SpotlightDeepLink.parse(original.identifier)
        XCTAssertEqual(parsed, original)
    }

    // MARK: - Identifier shape

    func test_identifier_useColonSeparator() {
        let link = SpotlightDeepLink(category: .course, id: "x")
        XCTAssertEqual(link.identifier, "course:x")
    }

    // MARK: - Parse rejects malformed input

    func test_parse_returnsNil_forUnknownCategory() {
        XCTAssertNil(SpotlightDeepLink.parse("unknown:abc"))
    }

    func test_parse_returnsNil_forMissingSeparator() {
        XCTAssertNil(SpotlightDeepLink.parse("courseabc"))
    }

    func test_parse_returnsNil_forEmptyId() {
        XCTAssertNil(SpotlightDeepLink.parse("course:"))
    }

    func test_parse_acceptsStudIpIdFormats() {
        let hexId = "a1b2c3d4e5f60718293a4b5c6d7e8f90"
        XCTAssertEqual(SpotlightDeepLink.parse("course:\(hexId)")?.id, hexId)
        let uuid = "11111111-1111-1111-1111-111111111111"
        XCTAssertEqual(SpotlightDeepLink.parse("file:\(uuid)")?.id, uuid)
        XCTAssertEqual(SpotlightDeepLink.parse("announcement:page1_news-1")?.id, "page1_news-1")
    }

    func test_parse_returnsNil_forPathOrQueryCharacters() {
        let malformed = [
            "course:abc/def",
            "course:../files",
            "file:abc?include=x",
            "file:abc%2Fdef",
            "announcement:abc#frag",
            "course:abc def",
            "course:abc:def",
            "course:abc.def",
            "course:äbc"
        ]
        for identifier in malformed {
            XCTAssertNil(SpotlightDeepLink.parse(identifier), identifier)
        }
    }

    func test_parse_returnsNil_forOverlongId() {
        let longId = String(repeating: "a", count: SpotlightDeepLink.maxIdLength + 1)
        XCTAssertNil(SpotlightDeepLink.parse("course:\(longId)"))
        let maxId = String(repeating: "a", count: SpotlightDeepLink.maxIdLength)
        XCTAssertNotNil(SpotlightDeepLink.parse("course:\(maxId)"))
    }

    // MARK: - Domain identifier scoping

    func test_domainIdentifier_includesCategoryPrefix() {
        XCTAssertEqual(SpotlightCategory.course.domainIdentifier, "de.studapp2.open.spotlight.course")
        XCTAssertEqual(SpotlightCategory.announcement.domainIdentifier, "de.studapp2.open.spotlight.announcement")
        XCTAssertEqual(SpotlightCategory.file.domainIdentifier, "de.studapp2.open.spotlight.file")
    }

    func test_domainIdentifiers_areDistinct() {
        let identifiers = SpotlightCategory.allCases.map(\.domainIdentifier)
        XCTAssertEqual(Set(identifiers).count, identifiers.count)
    }

    // MARK: - Privacy invariant – no PII in index

    /// The deep-link identifier may only contain the category name +
    /// the opaque Stud.IP UUID. Anything else (email, free-form text)
    /// would leak into the spotlight result row.
    func test_identifierContains_onlyCategoryAndId() {
        let link = SpotlightDeepLink(category: .announcement, id: "abc-def-123")
        let parts = link.identifier.split(separator: ":")
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(String(parts[0]), "announcement")
        XCTAssertEqual(String(parts[1]), "abc-def-123")
    }
}
