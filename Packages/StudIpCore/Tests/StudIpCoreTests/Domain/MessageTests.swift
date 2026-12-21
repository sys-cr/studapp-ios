//
//  MessageTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mapping JSON:API → Message domain.
//
//  Required coverage:
//    - `from(resource:orgId:)` sets `bodyHtml` = sanitized (XSS removed)
//    - `from(...)` sets `bodyPlain` = sanitized + entity-decoded
//    - `senderId` from the relationship surfaces as a property
//    - `withIsRead(_:)` returns a copy with the flag toggled
//    - Codable round-trip stays stable
//

@testable import StudIpCore
import XCTest

final class MessageTests: StudIpTestCase {
    func test_fromResource_sanitizesHtmlBody() {
        let resource = MessageResource(
            id: "m1",
            subject: "Klausurplan",
            message: "<p>OK</p><script>alert('xss')</script>",
            isRead: false,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            senderId: "user-42"
        )

        let msg = Message.from(resource: resource, orgId: "nord")

        XCTAssertFalse(msg.bodyHtml.lowercased().contains("script"))
        XCTAssertFalse(msg.bodyHtml.contains("alert"))
        XCTAssertTrue(msg.bodyHtml.contains("<p>OK</p>"))
    }

    func test_fromResource_buildsPlainTextFromSanitizedHtml() {
        let resource = MessageResource(
            id: "m2",
            subject: "Frist",
            message: "<p>Frist: <strong>10.05.</strong> &amp; Raum HS&nbsp;1</p>",
            isRead: false,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let msg = Message.from(resource: resource, orgId: "nord")

        // Plain text decodes &amp; and &nbsp; and strips tags
        XCTAssertFalse(msg.bodyPlain.contains("<"))
        XCTAssertFalse(msg.bodyPlain.contains("&amp;"))
        XCTAssertTrue(msg.bodyPlain.contains("Frist"))
        XCTAssertTrue(msg.bodyPlain.contains("10.05."))
    }

    func test_fromResource_carriesSenderId() {
        let resource = MessageResource(
            id: "m3",
            subject: "S",
            message: "M",
            isRead: false,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            senderId: "user-77"
        )

        let msg = Message.from(resource: resource, orgId: "nord")

        XCTAssertEqual(msg.senderId, "user-77")
    }

    func test_fromResource_acceptsMissingSender() {
        // System messages arrive without `relationships.sender` –
        // the decoder yields `senderId == nil`.
        let resource = MessageResource(
            id: "m4",
            subject: "System",
            message: "Wartung",
            isRead: false,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            senderId: nil
        )

        let msg = Message.from(resource: resource, orgId: "nord")

        XCTAssertNil(msg.senderId)
    }

    func test_withIsRead_returnsCopyWithToggledFlag() {
        let original = Message(
            id: "m5",
            orgId: "nord",
            subject: "S",
            bodyHtml: "<p>x</p>",
            bodyPlain: "x",
            senderId: "u-1",
            isRead: false,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let read = original.withIsRead(true)

        XCTAssertFalse(original.isRead, "Original wird nicht mutiert")
        XCTAssertTrue(read.isRead)
        XCTAssertEqual(read.id, original.id)
        XCTAssertEqual(read.subject, original.subject)
        XCTAssertEqual(read.senderId, original.senderId)
    }

    func test_codableRoundtrip() throws {
        let original = Message(
            id: "m6",
            orgId: "nord",
            subject: "S",
            bodyHtml: "<p>x</p>",
            bodyPlain: "x",
            senderId: "u-1",
            isRead: true,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Message.self, from: data)

        XCTAssertEqual(decoded, original)
    }
}
