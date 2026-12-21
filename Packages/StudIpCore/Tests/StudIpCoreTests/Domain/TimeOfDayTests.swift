//
//  TimeOfDayTests.swift
//  StudIpCore / Tests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for ``TimeOfDay`` (wall-clock wrapper).
//

@testable import StudIpCore
import XCTest

final class TimeOfDayTests: StudIpTestCase {
    func test_initRejectsOutOfRange() {
        XCTAssertNil(TimeOfDay(hour: -1, minute: 0))
        XCTAssertNil(TimeOfDay(hour: 24, minute: 0))
        XCTAssertNil(TimeOfDay(hour: 14, minute: -1))
        XCTAssertNil(TimeOfDay(hour: 14, minute: 60))
    }

    func test_initAcceptsBoundary() {
        XCTAssertNotNil(TimeOfDay(hour: 0, minute: 0))
        XCTAssertNotNil(TimeOfDay(hour: 23, minute: 59))
    }

    func test_parseHHmm() {
        let t = TimeOfDay(parsing: "08:15")
        XCTAssertEqual(t?.hour, 8)
        XCTAssertEqual(t?.minute, 15)
    }

    func test_parseHHmmss_ignoresSeconds() {
        // Stud.IP plugins sometimes append `:00`
        let t = TimeOfDay(parsing: "14:30:00")
        XCTAssertEqual(t?.hour, 14)
        XCTAssertEqual(t?.minute, 30)
    }

    func test_parseInvalidReturnsNil() {
        XCTAssertNil(TimeOfDay(parsing: "abc"))
        XCTAssertNil(TimeOfDay(parsing: "25:00"))
        XCTAssertNil(TimeOfDay(parsing: ""))
    }

    func test_descriptionIsZeroPaddedHHmm() throws {
        let t = try XCTUnwrap(TimeOfDay(hour: 8, minute: 5))
        XCTAssertEqual(t.description, "08:05")
    }

    func test_comparable() throws {
        let t1 = try XCTUnwrap(TimeOfDay(hour: 8, minute: 0))
        let t2 = try XCTUnwrap(TimeOfDay(hour: 8, minute: 30))
        let t3 = try XCTUnwrap(TimeOfDay(hour: 9, minute: 0))
        XCTAssertLessThan(t1, t2)
        XCTAssertLessThan(t2, t3)
        XCTAssertEqual([t3, t1, t2].sorted(), [t1, t2, t3])
    }

    func test_minutesSinceMidnight() {
        XCTAssertEqual(TimeOfDay(hour: 0, minute: 0)?.minutesSinceMidnight, 0)
        XCTAssertEqual(TimeOfDay(hour: 1, minute: 30)?.minutesSinceMidnight, 90)
        XCTAssertEqual(TimeOfDay(hour: 23, minute: 59)?.minutesSinceMidnight, 23 * 60 + 59)
    }

    func test_codableRoundtrip() throws {
        let original = try XCTUnwrap(TimeOfDay(hour: 14, minute: 23))
        let json = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(TimeOfDay.self, from: json)
        XCTAssertEqual(decoded, original)
        // Wire format is an `"HH:mm"` string, not `{ hour, minute }`
        let raw = String(data: json, encoding: .utf8)
        XCTAssertEqual(raw, "\"14:23\"")
    }
}
