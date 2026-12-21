//
//  MessageResourceTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decoder tests for `MessageResource`.
//
//  Stud.IP's `messages` resource exposes the sender only via
//  `relationships.sender.data.id` – the `JsonApiClient` decoder must
//  map that to `senderId` (analogous to `EventResource.ownerId` /
//  `ownerType`).
//

@testable import StudIpCore
import XCTest

final class MessageResourceTests: StudIpTestCase {
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    func test_decodes_singleMessage_withSenderRelationship() async throws {
        let json = #"""
        {
          "data": {
            "type": "messages",
            "id": "msg-1",
            "attributes": {
              "subject": "Klausurplan veröffentlicht",
              "message": "<p>Bitte einsehen.</p>",
              "is-read": false,
              "mkdate": "2026-05-02T10:00:00+00:00",
              "chdate": "2026-05-02T10:00:00+00:00"
            },
            "relationships": {
              "sender": {
                "data": { "type": "users", "id": "user-77" }
              }
            }
          }
        }
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), Data(json.utf8))
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            session: MockURLProtocol.makeSession()
        )

        let doc = try await client.fetch(MessageResource.self, at: "messages/msg-1")

        guard case let .single(msg) = doc.data else {
            return XCTFail("Expected single payload")
        }
        XCTAssertEqual(msg.id, "msg-1")
        XCTAssertEqual(msg.subject, "Klausurplan veröffentlicht")
        XCTAssertEqual(msg.message, "<p>Bitte einsehen.</p>")
        XCTAssertFalse(msg.isRead)
        XCTAssertEqual(msg.senderId, "user-77")
    }

    func test_decodes_collection_withMixedReadFlags() async throws {
        let json = #"""
        {
          "data": [
            {
              "type": "messages",
              "id": "msg-1",
              "attributes": {
                "subject": "Eins",
                "message": "<p>1</p>",
                "is-read": false,
                "mkdate": "2026-05-02T10:00:00+00:00",
                "chdate": "2026-05-02T10:00:00+00:00"
              },
              "relationships": {
                "sender": { "data": { "type": "users", "id": "u-1" } }
              }
            },
            {
              "type": "messages",
              "id": "msg-2",
              "attributes": {
                "subject": "Zwei",
                "message": "<p>2</p>",
                "is-read": true,
                "mkdate": "2026-05-01T10:00:00+00:00",
                "chdate": "2026-05-01T10:00:00+00:00"
              },
              "relationships": {
                "sender": { "data": { "type": "users", "id": "u-2" } }
              }
            }
          ]
        }
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), Data(json.utf8))
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            session: MockURLProtocol.makeSession()
        )

        let doc = try await client.fetch(MessageResource.self, at: "users/me/inbox")

        guard case let .collection(items) = doc.data else {
            return XCTFail("Expected collection payload")
        }
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].id, "msg-1")
        XCTAssertFalse(items[0].isRead)
        XCTAssertTrue(items[1].isRead)
        XCTAssertEqual(items[1].senderId, "u-2")
    }

    func test_decodes_systemMessage_withoutSender() async throws {
        // No `relationships.sender` → senderId must be `nil`.
        let json = #"""
        {
          "data": {
            "type": "messages",
            "id": "msg-sys",
            "attributes": {
              "subject": "Systemwartung",
              "message": "Wartung am Sonntag.",
              "is-read": false,
              "mkdate": "2026-05-02T10:00:00+00:00",
              "chdate": "2026-05-02T10:00:00+00:00"
            }
          }
        }
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), Data(json.utf8))
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            session: MockURLProtocol.makeSession()
        )

        let doc = try await client.fetch(MessageResource.self, at: "messages/msg-sys")

        guard case let .single(msg) = doc.data else {
            return XCTFail("Expected single payload")
        }
        XCTAssertNil(msg.senderId)
        XCTAssertEqual(msg.subject, "Systemwartung")
    }
}
