//
//  AnnouncementTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mapping JSON:API → Announcement domain.
//
//  Required coverage:
//    - `from(resource:orgId:seminarId:)` sets `bodyHtml` = sanitized
//    - `from(...)` sets `bodyPlain` = sanitized + entity-decoded
//    - `isExpired` reacts to past / future / nil
//    - Codable round-trip stays stable
//

@testable import StudIpCore
import XCTest

final class AnnouncementTests: StudIpTestCase {
    func test_fromResource_sanitizesHtmlBody() {
        let resource = AnnouncementResource(
            id: "n1",
            topic: "Topic",
            body: "<p>OK</p><script>alert('xss')</script>",
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_001_000),
            expire: nil
        )

        let announcement = Announcement.from(resource: resource, orgId: "nord")

        XCTAssertFalse(announcement.bodyHtml.lowercased().contains("script"))
        XCTAssertFalse(announcement.bodyHtml.contains("alert"))
        XCTAssertTrue(announcement.bodyHtml.contains("<p>OK</p>"))
    }

    func test_fromResource_buildsPlainTextFromSanitizedHtml() {
        let resource = AnnouncementResource(
            id: "n2",
            topic: "Topic",
            body: "<p>Frist: <strong>10.05.</strong> &amp; Raum HS&nbsp;1</p>",
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_000_000),
            expire: nil
        )

        let announcement = Announcement.from(resource: resource, orgId: "nord")

        XCTAssertEqual(announcement.bodyPlain, "Frist: 10.05. & Raum HS 1")
    }

    func test_fromResource_setsTenantAndOptionalSeminar() {
        let resource = AnnouncementResource(
            id: "n3",
            topic: "T",
            body: "<p>x</p>",
            mkdate: Date(),
            chdate: Date(),
            expire: nil
        )

        let global = Announcement.from(resource: resource, orgId: "nord")
        XCTAssertEqual(global.orgId, "nord")
        XCTAssertNil(global.seminarId)

        let bound = Announcement.from(resource: resource, orgId: "nord", seminarId: "course-42")
        XCTAssertEqual(bound.seminarId, "course-42")
    }

    func test_isExpired_reflectsExpireDate() {
        let past = Announcement(
            id: "x", orgId: "nord", topic: "T",
            bodyHtml: "", bodyPlain: "",
            mkdate: Date(), chdate: Date(),
            expire: Date(timeIntervalSinceNow: -100)
        )
        let future = Announcement(
            id: "y", orgId: "nord", topic: "T",
            bodyHtml: "", bodyPlain: "",
            mkdate: Date(), chdate: Date(),
            expire: Date(timeIntervalSinceNow: 100)
        )
        let none = Announcement(
            id: "z", orgId: "nord", topic: "T",
            bodyHtml: "", bodyPlain: "",
            mkdate: Date(), chdate: Date(),
            expire: nil
        )

        XCTAssertTrue(past.isExpired)
        XCTAssertFalse(future.isExpired)
        XCTAssertFalse(none.isExpired)
    }

    func test_codableRoundtrip() throws {
        let original = Announcement(
            id: "abc",
            orgId: "nord",
            seminarId: "course-1",
            topic: "Topic",
            bodyHtml: "<p>x</p>",
            bodyPlain: "x",
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_001_000),
            expire: Date(timeIntervalSince1970: 1_800_000_000)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(original)
        let restored = try decoder.decode(Announcement.self, from: data)

        XCTAssertEqual(restored, original)
    }
}
