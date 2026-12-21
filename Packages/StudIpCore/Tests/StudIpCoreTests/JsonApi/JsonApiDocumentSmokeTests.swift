//
//  JsonApiDocumentSmokeTests.swift
//  StudIpJsonApiTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Smoke tests for the JSON:API envelope types.
//

@testable import StudIpCore
import XCTest

final class JsonApiDocumentSmokeTests: StudIpTestCase {
    /// `JsonApiError` initializes correctly and is Equatable.
    func test_jsonApiError_equality() {
        let a = JsonApiError(status: 404, title: "Not Found")
        let b = JsonApiError(status: 404, title: "Not Found")
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.status, 404)
        XCTAssertEqual(a.title, "Not Found")
        XCTAssertNil(a.detail)
    }

    /// `JsonApiLinks` decodes the `self` key into the Swift property `selfLink`.
    func test_jsonApiLinks_decodesSelfKey() throws {
        let json = #"{"self":"/v1/semesters","next":null}"#.data(using: .utf8)!
        let links = try JSONDecoder().decode(JsonApiLinks.self, from: json)
        XCTAssertEqual(links.selfLink, "/v1/semesters")
        XCTAssertNil(links.next)
    }

    /// `AnyJsonApiValue` can represent a nested meta object.
    func test_anyJsonApiValue_canRepresentNested() {
        let value: AnyJsonApiValue = .object([
            "total": .integer(42),
            "tags": .array([.string("foo"), .string("bar")]),
            "none": .null
        ])
        if case let .object(dict) = value {
            XCTAssertEqual(dict.count, 3)
        } else {
            XCTFail("Expected .object")
        }
    }

    /// A paginated collection reports how many entries it holds in total.
    func test_pageTotal_readsTheCountFromMeta() {
        struct DummyResource: JsonApiResource {
            static let type = "dummy"
            let id: String
        }
        let counted = JsonApiDocument<DummyResource>(
            data: .collection([]),
            meta: ["page": .object(["offset": .integer(0), "limit": .integer(1), "total": .integer(172)])]
        )
        let uncounted = JsonApiDocument<DummyResource>(data: .collection([]))
        XCTAssertEqual(counted.pageTotal, 172)
        XCTAssertNil(uncounted.pageTotal)
    }

    /// The payload enum holds both single and collection.
    func test_payload_variants() {
        struct DummyResource: JsonApiResource {
            static let type = "dummy"
            let id: String
        }
        let single: JsonApiDocument<DummyResource>.Payload = .single(DummyResource(id: "1"))
        let collection: JsonApiDocument<DummyResource>.Payload = .collection([
            DummyResource(id: "1"), DummyResource(id: "2")
        ])

        switch single {
        case let .single(r): XCTAssertEqual(r.id, "1")
        case .collection: XCTFail("Expected .single")
        }

        switch collection {
        case let .collection(list): XCTAssertEqual(list.count, 2)
        case .single: XCTFail("Expected .collection")
        }
    }
}
