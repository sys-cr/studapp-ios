//
//  TreeNodeCourseInfoTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decoder freeze tests for the `tree-node/<id>/courseinfo`
//  payload. Stud.IP returns a plain `{ "courses": N }` object
//  (NOT a JSON:API document – the route is registered as
//  `NonJsonApiController`). The catalogue browse uses this count
//  to prune empty subtrees, so a wire-format drift would silently
//  hide every node.
//

@testable import StudIpCore
import XCTest

final class TreeNodeCourseInfoTests: StudIpTestCase {
    func test_decodes_positiveIntegerCount() throws {
        let json = Data(#"{"courses":11}"#.utf8)
        XCTAssertEqual(try JsonApiClient.decodeCourseInfoCount(from: json), 11)
    }

    func test_decodes_zeroCount() throws {
        let json = Data(#"{"courses":0}"#.utf8)
        XCTAssertEqual(try JsonApiClient.decodeCourseInfoCount(from: json), 0)
    }

    /// Some Stud.IP installs JSON-encode the count as a string
    /// when the underlying field is a `bigint` – the decoder
    /// accepts either form so a config drift doesn't break browse.
    func test_decodes_stringEncodedCount() throws {
        let json = Data(#"{"courses":"42"}"#.utf8)
        XCTAssertEqual(try JsonApiClient.decodeCourseInfoCount(from: json), 42)
    }

    func test_decodes_wholeNumberEncodedAsDouble() throws {
        let json = Data(#"{"courses":7.0}"#.utf8)
        XCTAssertEqual(try JsonApiClient.decodeCourseInfoCount(from: json), 7)
    }

    /// A count outside the `Int` range, a negative, fractional or
    /// non-numeric one is as unusable as a missing one.
    func test_rejects_unusableCounts() {
        for payload in [
            #"{"courses":1e300}"#,
            #"{"courses":-1e300}"#,
            #"{"courses":-3}"#,
            #"{"courses":"-3"}"#,
            #"{"courses":2.5}"#,
            #"{"courses":"NaN"}"#,
            #"{"courses":"Infinity"}"#,
            #"{"courses":"1e300"}"#
        ] {
            XCTAssertThrowsError(try JsonApiClient.decodeCourseInfoCount(from: Data(payload.utf8)), payload) { error in
                XCTAssertEqual((error as? JsonApiError)?.code, "decode", payload)
            }
        }
    }

    func test_rejects_payloadWithoutCoursesKey() {
        let json = Data(#"{"foo":1}"#.utf8)
        XCTAssertThrowsError(try JsonApiClient.decodeCourseInfoCount(from: json)) { error in
            guard let err = error as? JsonApiError else {
                XCTFail("expected JsonApiError, got \(error)")
                return
            }
            XCTAssertEqual(err.code, "decode")
        }
    }

    func test_rejects_nonJsonPayload() {
        let bytes = Data("not-json".utf8)
        XCTAssertThrowsError(try JsonApiClient.decodeCourseInfoCount(from: bytes))
    }
}
