//
//  EventTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mapping JSON:API → Event domain.
//

@testable import StudIpCore
import XCTest

final class EventTests: StudIpTestCase {
    func test_fromResource_sanitizesHtmlDescription() {
        let resource = EventResource(
            id: "e1",
            title: "Vorlesung",
            description: "<p>Pflicht</p><script>alert(1)</script>",
            location: "HS 1",
            categories: ["Vorlesung"],
            start: Date(timeIntervalSince1970: 1_700_000_000),
            end: Date(timeIntervalSince1970: 1_700_003_600),
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let event = Event.from(resource: resource, orgId: "nord")

        XCTAssertFalse(event.descriptionHtml.lowercased().contains("script"))
        XCTAssertFalse(event.descriptionHtml.contains("alert"))
        XCTAssertTrue(event.descriptionHtml.contains("<p>Pflicht</p>"))
    }

    // MARK: - Owner relationship → courseId

    func test_fromResource_handlesMissingDescription() {
        let resource = EventResource(
            id: "e2",
            title: "Termin",
            description: nil,
            location: nil,
            categories: nil,
            start: Date(timeIntervalSince1970: 1_700_000_000),
            end: Date(timeIntervalSince1970: 1_700_003_600),
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let event = Event.from(resource: resource, orgId: "nord")

        XCTAssertEqual(event.descriptionHtml, "")
        XCTAssertEqual(event.descriptionPlain, "")
        XCTAssertEqual(event.categories, [])
        XCTAssertNil(event.location)
        XCTAssertFalse(event.isCancelled)
    }

    func test_duration_computesDelta() {
        let event = Event(
            id: "e", orgId: "nord", title: "T",
            start: Date(timeIntervalSince1970: 1_000),
            end: Date(timeIntervalSince1970: 4_600),
            mkdate: Date(), chdate: Date()
        )
        XCTAssertEqual(event.duration, 3_600, accuracy: 0.001)
    }

    func test_duration_isZero_whenEndBeforeStart() {
        let event = Event(
            id: "e", orgId: "nord", title: "T",
            start: Date(timeIntervalSince1970: 5_000),
            end: Date(timeIntervalSince1970: 4_000), // invalid – server bug
            mkdate: Date(), chdate: Date()
        )
        XCTAssertEqual(event.duration, 0)
    }

    func test_isMultiDay_detectsCalendarDayCrossing() throws {
        // 2026-05-01 23:30 UTC to 2026-05-02 00:30 UTC
        let calendar = Calendar(identifier: .gregorian)
        var components = try calendar.dateComponents(in: XCTUnwrap(TimeZone(identifier: "UTC")), from: Date())
        components.year = 2_026
        components.month = 5
        components.day = 1
        components.hour = 23
        components.minute = 30
        let start = try XCTUnwrap(calendar.date(from: components))

        components.day = 2
        components.hour = 0
        components.minute = 30
        let end = try XCTUnwrap(calendar.date(from: components))

        let event = Event(
            id: "e", orgId: "nord", title: "T",
            start: start, end: end,
            mkdate: Date(), chdate: Date()
        )

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertTrue(event.isMultiDay(in: utcCal))
    }

    func test_isMultiDay_falseForSingleCalendarDay() throws {
        let calendar = Calendar(identifier: .gregorian)
        var components = try calendar.dateComponents(in: XCTUnwrap(TimeZone(identifier: "UTC")), from: Date())
        components.year = 2_026
        components.month = 5
        components.day = 1
        components.hour = 9
        components.minute = 0
        let start = try XCTUnwrap(calendar.date(from: components))

        components.hour = 11
        let end = try XCTUnwrap(calendar.date(from: components))

        let event = Event(
            id: "e", orgId: "nord", title: "T",
            start: start, end: end,
            mkdate: Date(), chdate: Date()
        )

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        XCTAssertFalse(event.isMultiDay(in: utcCal))
    }

    func test_isUpcoming_andOngoing() {
        let now = Date()
        let upcoming = Event(
            id: "u", orgId: "nord", title: "U",
            start: now.addingTimeInterval(3_600),
            end: now.addingTimeInterval(7_200),
            mkdate: Date(), chdate: Date()
        )
        let ongoing = Event(
            id: "o", orgId: "nord", title: "O",
            start: now.addingTimeInterval(-1_800),
            end: now.addingTimeInterval(1_800),
            mkdate: Date(), chdate: Date()
        )
        let past = Event(
            id: "p", orgId: "nord", title: "P",
            start: now.addingTimeInterval(-7_200),
            end: now.addingTimeInterval(-3_600),
            mkdate: Date(), chdate: Date()
        )

        XCTAssertTrue(upcoming.isUpcoming)
        XCTAssertFalse(upcoming.isOngoing)

        XCTAssertFalse(ongoing.isUpcoming)
        XCTAssertTrue(ongoing.isOngoing)

        XCTAssertFalse(past.isUpcoming)
        XCTAssertFalse(past.isOngoing)
    }

    func test_codableRoundtrip() throws {
        let original = Event(
            id: "e",
            orgId: "nord",
            courseId: "course-1",
            title: "Vorlesung",
            descriptionHtml: "<p>x</p>",
            descriptionPlain: "x",
            location: "HS 1",
            categories: ["Vorlesung", "Klausur"],
            start: Date(timeIntervalSince1970: 1_700_000_000),
            end: Date(timeIntervalSince1970: 1_700_003_600),
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_001_000),
            isCancelled: true
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(original)
        let restored = try decoder.decode(Event.self, from: data)

        XCTAssertEqual(restored, original)
    }

    // MARK: - Next session

    func test_splitNextSession_skipsCancelledSessions() {
        let cancelled = Self.session("a", hour: 1, cancelled: true)
        let regular = Self.session("b", hour: 2)
        let later = Self.session("c", hour: 3)

        let split = Event.splitNextSession([cancelled, regular, later])

        XCTAssertEqual(split.next?.id, "b")
        XCTAssertEqual(split.others.map(\.id), ["a", "c"])
    }

    func test_splitNextSession_allCancelled_hasNoNextSession() {
        let split = Event.splitNextSession([Self.session("a", hour: 1, cancelled: true)])

        XCTAssertNil(split.next)
        XCTAssertEqual(split.others.map(\.id), ["a"])
    }

    private static func session(_ id: String, hour: Double, cancelled: Bool = false) -> Event {
        let start = Date(timeIntervalSince1970: 1_700_000_000 + hour * 3_600)
        return Event(
            id: id, orgId: "nord", title: id,
            start: start, end: start.addingTimeInterval(5_400),
            mkdate: start, chdate: start, isCancelled: cancelled
        )
    }
}
