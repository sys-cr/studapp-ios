//
//  IncludedResourceDecodingTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Verifies that top-level `included` compound resources (from
//  `?include=…`) are surfaced by the decoder – needed so a
//  course-membership's user display name can be resolved without a
//  per-member round-trip.
//

@testable import StudIpCore
import XCTest

final class IncludedResourceDecodingTests: StudIpTestCase {
    /// A `course-memberships` collection with an `included` `users` array
    /// decodes both the primary memberships and the included users, and the
    /// user's `formatted-name` is readable from the included resource.
    func test_decodeDocument_surfacesIncludedUsers() throws {
        let json = """
        {
          "data": [
            {
              "type": "course-memberships",
              "id": "m1",
              "attributes": { "permission": "dozent", "group": 0, "label": "" },
              "relationships": { "user": { "data": { "type": "users", "id": "u1" } } }
            },
            {
              "type": "course-memberships",
              "id": "m2",
              "attributes": { "permission": "user", "group": 2, "label": "" },
              "relationships": { "user": { "data": { "type": "users", "id": "u2" } } }
            }
          ],
          "included": [
            {
              "type": "users",
              "id": "u1",
              "attributes": { "formatted-name": "Prof. Dr. Ada Lovelace", "given-name": "Ada", "family-name": "Lovelace" }
            },
            {
              "type": "users",
              "id": "u2",
              "attributes": { "given-name": "Alan", "family-name": "Turing" }
            }
          ]
        }
        """.data(using: .utf8)!

        let doc = try JsonApiClient.decodeDocument(CourseMembershipResource.self, from: json)

        // Primary memberships.
        guard case let .collection(members) = doc.data else {
            return XCTFail("expected a collection")
        }
        XCTAssertEqual(members.map(\.id), ["m1", "m2"])
        XCTAssertEqual(members.first?.userId, "u1")

        // Included users are surfaced, not discarded.
        XCTAssertEqual(doc.included.count, 2)
        let u1 = doc.included.first { $0.id == "u1" }
        if case let .string(name)? = u1?.rawAttributes["formatted-name"] {
            XCTAssertEqual(name, "Prof. Dr. Ada Lovelace")
        } else {
            XCTFail("formatted-name not surfaced on included user")
        }
    }

    /// `jsonToAnyValue` disambiguates booleans from integers (a JSON `true`
    /// must not collapse to `1`).
    func test_jsonToAnyValue_keepsBooleanDistinctFromInteger() {
        if case .boolean(true) = JsonApiClient.jsonToAnyValue(true) {} else {
            XCTFail("expected .boolean(true)")
        }
        if case .integer(1) = JsonApiClient.jsonToAnyValue(1) {} else {
            XCTFail("expected .integer(1)")
        }
    }

    /// The collection's `meta.page.total` survives decoding, so a count can
    /// be read from a single one-entry page.
    func test_decodeDocument_keepsThePageTotal() throws {
        let json = """
        {
          "meta": { "page": { "offset": 0, "limit": 1, "total": 172 } },
          "data": [
            { "type": "course-memberships", "id": "m1", "attributes": { "permission": "autor" } }
          ]
        }
        """.data(using: .utf8)!

        let doc = try JsonApiClient.decodeDocument(CourseMembershipResource.self, from: json)

        XCTAssertEqual(doc.pageTotal, 172)
    }
}
