//
//  ICalendarDocumentTests.swift
//  StudIpCoreTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class ICalendarDocumentTests: StudIpTestCase {
    private func event(
        id: String = "e1",
        title: String = "Diskrete Mathematik",
        location: String? = nil,
        end: TimeInterval = 1_789_005_400
    ) -> Event {
        Event(
            id: id,
            orgId: "org",
            title: title,
            location: location,
            start: Date(timeIntervalSince1970: 1_789_000_000),
            end: Date(timeIntervalSince1970: end),
            mkdate: Date(timeIntervalSince1970: 1_780_000_000),
            chdate: Date(timeIntervalSince1970: 1_780_000_000)
        )
    }

    func test_documentIsWrappedAndUsesCrlf() {
        let ics = ICalendarDocument.build(events: [self.event()])

        XCTAssertTrue(ics.hasPrefix("BEGIN:VCALENDAR\r\n"))
        XCTAssertTrue(ics.hasSuffix("END:VCALENDAR\r\n"))
        XCTAssertTrue(ics.contains("BEGIN:VEVENT\r\n"))
        XCTAssertFalse(ics.contains("\n\n"))
    }

    func test_timestampsAreUtcBasicFormat() {
        let ics = ICalendarDocument.build(events: [self.event()])

        // 1789000000 = 2026-09-10T00:26:40Z
        XCTAssertTrue(ics.contains("DTSTART:20260910T002640Z"))
        XCTAssertTrue(ics.contains("DTEND:20260910T015640Z"))
    }

    /// Calendars refuse a file with an end that is not after its start.
    func test_endBeforeStart_isLeftOut() {
        let ics = ICalendarDocument.build(events: [
            self.event(id: "a", end: 1_788_999_000), self.event(id: "b", end: 1_789_000_000)
        ])

        XCTAssertEqual(ics.components(separatedBy: "DTSTART:").count - 1, 2)
        XCTAssertFalse(ics.contains("DTEND"))
    }

    /// RFC 5545 requires DTSTAMP on every VEVENT; strict importers reject
    /// the whole file without it.
    func test_everyEventCarriesTheGenerationTimeAsDtstamp() {
        let ics = ICalendarDocument.build(
            events: [self.event(id: "a"), self.event(id: "b")],
            generatedAt: Date(timeIntervalSince1970: 1_789_000_000)
        )

        XCTAssertEqual(ics.components(separatedBy: "DTSTAMP:20260910T002640Z\r\n").count - 1, 2)
    }

    func test_uidIsEscapedLikeAnyTextValue() {
        let ics = ICalendarDocument.build(events: [self.event(id: "a;b,c")])

        XCTAssertTrue(ics.contains(#"UID:a\;b\,c@studapp2"#))
    }

    /// An unescaped semicolon or comma ends the value early, so the rest of the
    /// title silently turns into something the importing app misreads.
    func test_separatorsInTextAreEscaped() {
        let ics = ICalendarDocument.build(
            events: [self.event(title: "Recht; Wirtschaft, Teil 2", location: "Raum A, 1. OG")]
        )

        XCTAssertTrue(ics.contains(#"SUMMARY:Recht\; Wirtschaft\, Teil 2"#))
        XCTAssertTrue(ics.contains(#"LOCATION:Raum A\, 1. OG"#))
    }

    func test_backslashIsEscapedBeforeTheEscapesItWouldSwallow() {
        let ics = ICalendarDocument.build(events: [self.event(title: #"a\b;c"#)])

        XCTAssertTrue(ics.contains(#"SUMMARY:a\\b\;c"#))
    }

    /// The number belongs in its own field: a calendar shows the summary, and a
    /// title starting with a code reads as noise in a week view.
    func test_courseNumberMovesOutOfTheTitle() {
        let ics = ICalendarDocument.build(
            events: [self.event(title: "MASS26.774 Diskrete Mathematik")],
            courseNumberLabel: { "Nr. \($0)" }
        )

        XCTAssertTrue(ics.contains("SUMMARY:Diskrete Mathematik"))
        XCTAssertTrue(ics.contains("DESCRIPTION:Nr. MASS26.774"))
    }

    func test_topicAndKindOfTheSessionAreIncluded() {
        let ics = ICalendarDocument.build(
            events: [Event(
                id: "e1", orgId: "org", courseId: "c1", title: "MASS26.774 Diskrete Mathematik",
                descriptionPlain: "Graphen; Bäume", categories: ["Vorlesung", "Übung, Tutorium"],
                start: Date(timeIntervalSince1970: 0), end: Date(timeIntervalSince1970: 60),
                mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0)
            )],
            courseNumberLabel: { "Nr. \($0)" }
        )

        XCTAssertTrue(ics.contains(#"DESCRIPTION:Nr. MASS26.774\nGraphen\; Bäume"#), ics)
        XCTAssertTrue(ics.contains(#"CATEGORIES:Vorlesung,Übung\, Tutorium"#), ics)
    }

    func test_titleWithoutACodeGetsNoDescription() {
        let ics = ICalendarDocument.build(events: [self.event(title: "Sondertermin: Klausur")])

        XCTAssertFalse(ics.contains("DESCRIPTION:"))
    }

    func test_emptyLocationIsOmittedRatherThanWrittenBlank() {
        let ics = ICalendarDocument.build(events: [self.event(location: "")])

        XCTAssertFalse(ics.contains("LOCATION:"))
    }
}
