//
//  DateDecodingTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A timestamp no calendar knows is a decoding error: code further on turns
//  dates into `Int`, which traps on such a value.
//

@testable import StudIpCore
import XCTest

final class DateDecodingTests: StudIpTestCase {
    func test_epochSeconds_asNumberOrString_areAccepted() throws {
        for value in ["0", "1714563600", "\"1714563600\"", "-86400"] {
            XCTAssertNoThrow(try self.semester(start: value), value)
        }
        XCTAssertEqual(try self.semester(start: "\"1714563600\"").start, Date(timeIntervalSince1970: 1_714_563_600))
    }

    func test_implausibleDates_areRejected() {
        let implausible = [
            "1e300", "-1e300", "\"1e300\"", "\"inf\"", "\"nan\"", "\"-infinity\"", "253402300800",
            "\"292277026596-12-04T15:30:07+00:00\"",
        ]
        for value in implausible {
            XCTAssertThrowsError(try self.semester(start: value), value)
        }
    }

    func test_theOuterBounds_areAccepted() throws {
        for value in ["-62135596800", "253402300799"] {
            XCTAssertNoThrow(try self.semester(start: value), value)
        }
    }

    private func semester(start: String) throws -> SemesterResource {
        let json = """
        {"data": {"type": "semesters", "id": "s1", "attributes": {
            "title": "SoSe", "token": "", "visible": true, "is-current": true,
            "start": \(start), "end": 1727776800,
            "start-of-lectures": 1714563600, "end-of-lectures": 1714563600
        }}}
        """
        let document = try JsonApiClient.decodeDocument(SemesterResource.self, from: Data(json.utf8))
        guard case let .single(resource) = document.data else { throw CocoaError(.coderReadCorrupt) }
        return resource
    }
}
