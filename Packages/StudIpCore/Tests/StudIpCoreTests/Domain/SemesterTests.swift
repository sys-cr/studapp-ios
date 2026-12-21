//
//  SemesterTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mapping JSON:API → Semester domain
//  + sorting + Codable round-trip.
//

@testable import StudIpCore
import XCTest

final class SemesterTests: StudIpTestCase {
    // MARK: - Resource → Domain mapping

    func test_fromResource_mapsAllAttributes() {
        let resource = SemesterResource(
            id: "19df00ac",
            title: "Sommersemester 2026 (Demo)",
            token: "SoSe26",
            start: Date(timeIntervalSince1970: 1_775_001_600),
            end: Date(timeIntervalSince1970: 1_790_726_400),
            startOfLectures: Date(timeIntervalSince1970: 1_775_520_000),
            endOfLectures: Date(timeIntervalSince1970: 1_784_419_200),
            visible: true,
            isCurrent: true
        )

        let semester = Semester.from(resource: resource, orgId: "nord")

        XCTAssertEqual(semester.id, "19df00ac")
        XCTAssertEqual(semester.orgId, "nord")
        XCTAssertEqual(semester.title, "Sommersemester 2026 (Demo)")
        XCTAssertEqual(semester.token, "SoSe26")
        XCTAssertEqual(semester.start, resource.start)
        XCTAssertEqual(semester.end, resource.end)
        XCTAssertEqual(semester.startOfLectures, resource.startOfLectures)
        XCTAssertEqual(semester.endOfLectures, resource.endOfLectures)
        XCTAssertTrue(semester.visible)
        XCTAssertTrue(semester.isCurrent)
    }

    func test_fromResource_handlesEmptyToken() {
        // Stud.IP default demo semesters have `token == ""`.
        let resource = SemesterResource(
            id: "322f640f",
            title: "SoSe 2025",
            token: "",
            start: Date(timeIntervalSince1970: 1_743_458_400),
            end: Date(timeIntervalSince1970: 1_759_269_599),
            startOfLectures: Date(timeIntervalSince1970: 1_744_588_800),
            endOfLectures: Date(timeIntervalSince1970: 1_752_966_399),
            visible: true,
            isCurrent: false
        )

        let semester = Semester.from(resource: resource, orgId: "nord")

        XCTAssertEqual(semester.token, "")
    }

    // MARK: - Decoder (kebab-case coding keys)

    func test_decoder_translatesKebabCaseKeys() throws {
        // Exact wire snapshot of `GET /jsonapi.php/v1/semesters/{id}` –
        // Stud.IP's `Semesters.php` schema emits kebab-case
        // (`start-of-lectures`, `is-current`).
        let json = """
        {
          "id": "19df00ac",
          "title": "Sommersemester 2026 (Demo)",
          "token": "SoSe26",
          "start": "2026-04-01T02:00:00+02:00",
          "end": "2026-09-30T02:00:00+02:00",
          "start-of-lectures": "2026-04-07T02:00:00+02:00",
          "end-of-lectures": "2026-07-17T02:00:00+02:00",
          "visible": true,
          "is-current": true
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let resource = try decoder.decode(SemesterResource.self, from: json)

        XCTAssertEqual(resource.id, "19df00ac")
        XCTAssertEqual(resource.token, "SoSe26")
        XCTAssertTrue(resource.isCurrent)
        // Lecture start ≠ semester start: proves both date fields are
        // mapped correctly.
        XCTAssertNotEqual(resource.startOfLectures, resource.start)
        XCTAssertNotEqual(resource.endOfLectures, resource.end)
    }

    // MARK: - Sorting

    func test_chronological_sortsAscendingByStart() {
        let ws25 = Self.makeSemester(
            id: "ws25",
            start: Date(timeIntervalSince1970: 1_759_276_800)
        )
        let ss26 = Self.makeSemester(
            id: "ss26",
            start: Date(timeIntervalSince1970: 1_775_001_600)
        )
        let ss25 = Self.makeSemester(
            id: "ss25",
            start: Date(timeIntervalSince1970: 1_743_458_400)
        )

        let sorted = [ws25, ss26, ss25].sorted(by: Semester.chronological)

        XCTAssertEqual(sorted.map(\.id), ["ss25", "ws25", "ss26"])
    }

    func test_chronological_breaksTiesByIdLexicographically() {
        // Demo data: two semesters can share the same `start` (Stud.IP
        // default records vs. demo records). Sorting must stay
        // deterministic for snapshot tests.
        let same = Date(timeIntervalSince1970: 1_775_001_600)
        let bbb = Self.makeSemester(id: "bbb", start: same)
        let aaa = Self.makeSemester(id: "aaa", start: same)

        let sorted = [bbb, aaa].sorted(by: Semester.chronological)

        XCTAssertEqual(sorted.map(\.id), ["aaa", "bbb"])
    }

    // MARK: - Codable round-trip

    func test_codableRoundtrip() throws {
        let original = Semester(
            id: "ss26",
            orgId: "nord",
            title: "Sommersemester 2026",
            token: "SoSe26",
            start: Date(timeIntervalSince1970: 1_775_001_600),
            end: Date(timeIntervalSince1970: 1_790_726_400),
            startOfLectures: Date(timeIntervalSince1970: 1_775_520_000),
            endOfLectures: Date(timeIntervalSince1970: 1_784_419_200),
            visible: true,
            isCurrent: true
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(original)
        let restored = try decoder.decode(Semester.self, from: data)

        XCTAssertEqual(restored, original)
    }

    // MARK: - Helpers

    private static func makeSemester(id: String, start: Date) -> Semester {
        Semester(
            id: id,
            orgId: "nord",
            title: id.uppercased(),
            token: id,
            start: start,
            end: start.addingTimeInterval(86_400 * 180),
            startOfLectures: start.addingTimeInterval(86_400 * 7),
            endOfLectures: start.addingTimeInterval(86_400 * 100),
            visible: true,
            isCurrent: false
        )
    }

    // MARK: - Schedule filter

    func test_scheduleTimestamp_isTheSemesterMidpoint() {
        let semester = Semester(
            id: "s",
            orgId: "dev",
            title: "S",
            start: Date(timeIntervalSince1970: 1_000),
            end: Date(timeIntervalSince1970: 3_000),
            startOfLectures: Date(timeIntervalSince1970: 1_500),
            endOfLectures: Date(timeIntervalSince1970: 2_800)
        )
        XCTAssertEqual(semester.scheduleTimestamp, 2_000)
    }
}
