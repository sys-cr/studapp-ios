//
//  ScheduleWeekProjectionTests.swift
//  StudIpCoreTests / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for the ``ScheduleWeekProjection`` pure function.
//
//  The timetable is a weekly template: every slot shows in its
//  weekday/time cell regardless of recurrence range, exceptions or
//  interval; only today's weekday column is highlighted.
//

@testable import StudIpCore
import XCTest

final class ScheduleWeekProjectionTests: StudIpTestCase {
    // MARK: - Test setup

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.locale = Locale(identifier: "de_DE")
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return cal
    }()

    /// Tuesday 2026-05-12, 11:00 local.
    private static let tuesday: Date = {
        var components = DateComponents()
        components.year = 2_026
        components.month = 5
        components.day = 12
        components.hour = 11
        return calendar.date(from: components)!
    }()

    private static let configuration = ScheduleWeekProjection.Configuration(
        courseColorLookup: { courseId in
            // Test map: course-1 → 2 (red), course-7 → 5 (green), course-zero → 0 (dark violet).
            ["course-1": 2, "course-7": 5, "course-zero": 0][courseId]
        },
        voiceOverFormat: "%1$@, %2$@ bis %3$@, %4$@",
        weekdayShortSymbols: ["Mo", "Di", "Mi", "Do", "Fr"]
    )

    private func project(_ slots: [ScheduleSlot], today: Date = tuesday) -> ScheduleWeekRenderModel {
        ScheduleWeekProjection.project(
            slots: slots,
            today: today,
            calendar: Self.calendar,
            configuration: Self.configuration
        )
    }

    // MARK: - Columns

    func test_project_returnsFiveWeekdayColumns_andHighlightsTodaysWeekday() {
        let model = self.project([])

        XCTAssertEqual(model.state, .loaded)
        XCTAssertEqual(model.days.map(\.weekday), [1, 2, 3, 4, 5])
        XCTAssertEqual(model.days.map(\.dayShort), ["Mo", "Di", "Mi", "Do", "Fr"])
        XCTAssertEqual(model.days.map(\.isToday), [false, true, false, false, false])
    }

    func test_project_highlightsNoColumnOnWeekend() throws {
        let saturday = try XCTUnwrap(Self.calendar.date(byAdding: .day, value: 4, to: Self.tuesday))
        let model = self.project([], today: saturday)

        XCTAssertFalse(model.days.contains(where: \.isToday))
    }

    // MARK: - Personal slots

    func test_project_personalSlot_landsOnItsWeekday() {
        let slot = self.personalSlot(id: "p-1", weekday: 1, hour: 14, minute: 0, end: 15, endMinute: 30)

        let model = self.project([slot])

        XCTAssertEqual(model.days[0].blocks.count, 1, "Mo soll den persönlichen Slot enthalten")
        XCTAssertEqual(model.days[1].blocks.count, 0, "Di soll leer sein")
        let block = model.days[0].blocks[0]
        XCTAssertEqual(block.title, "Personal-p-1")
        XCTAssertEqual(block.startMinutes, (14 - 8) * 60)
        XCTAssertEqual(block.endMinutes, (15 - 8) * 60 + 30)
        XCTAssertNil(block.colorGroup, "Personal slots carry no course colour and render in the brand colour")
        XCTAssertEqual(block.weekInterval, 1)
    }

    // MARK: - Course slots are date independent

    func test_project_courseSlot_showsEvenOutsideItsRecurrenceRangeAndOnExdates() {
        let recurrence = WeeklyRecurrence(
            interval: 1,
            dtstart: self.date(2_026, 4, 1),
            until: self.date(2_026, 4, 30),
            exdates: [self.date(2_026, 4, 13)]
        )
        let slot = self.courseSlot(id: "c-old", courseId: "course-1", weekday: 1, recurrence: recurrence)

        let model = self.project([slot], today: self.date(2_026, 9, 18))

        XCTAssertEqual(model.days[0].blocks.map(\.id), ["c-old"])
    }

    func test_project_courseSlot_carriesWeekInterval() {
        let recurrence = WeeklyRecurrence(
            interval: 2,
            dtstart: self.date(2_026, 4, 20),
            until: self.date(2_026, 7, 12),
            exdates: []
        )
        let slot = self.courseSlot(id: "c-biweekly", courseId: "course-1", weekday: 1, recurrence: recurrence)

        let block = self.project([slot]).days[0].blocks[0]

        XCTAssertEqual(block.weekInterval, 2)
    }

    // MARK: - Course color lookup

    func test_project_courseSlot_usesColorLookup() {
        let slot = self.courseSlot(id: "c-1", courseId: "course-7", weekday: 2, recurrence: nil)

        XCTAssertEqual(self.project([slot]).days[1].blocks.first?.colorGroup, 5)
    }

    func test_project_courseSlot_keepsColorGroupZero() {
        let slot = self.courseSlot(id: "c-0", courseId: "course-zero", weekday: 1, recurrence: nil)

        XCTAssertEqual(self.project([slot]).days[0].blocks.first?.colorGroup, 0)
    }

    func test_project_courseSlot_withoutUserColor_usesDeterministicFallback() {
        let slot = self.courseSlot(id: "c-2", courseId: "course-unknown", weekday: 3, recurrence: nil)

        let colorGroup = self.project([slot]).days[2].blocks.first?.colorGroup

        XCTAssertEqual(colorGroup, ScheduleWeekProjection.deterministicColorGroup(forCourseId: "course-unknown"))
    }

    // MARK: - VoiceOver

    func test_project_voiceOverLabel_hasWeekdayTimesTitleAndLocation_butNoDate() {
        let slot = self.courseSlot(id: "c-1", courseId: "course-1", weekday: 4, recurrence: nil)

        let label = self.project([slot]).days[3].blocks[0].voiceOverLabel

        XCTAssertEqual(label, "Do, 08:15 bis 09:45, Vorlesung, Hörsaal 3")
    }

    // MARK: - Sorting

    func test_project_blocks_sortedByStartTime() {
        let slots = [
            self.personalSlot(id: "late", weekday: 1, hour: 14, minute: 0, end: 15, endMinute: 30),
            self.personalSlot(id: "early", weekday: 1, hour: 8, minute: 15, end: 9, endMinute: 45),
            self.personalSlot(id: "mid", weekday: 1, hour: 10, minute: 30, end: 12, endMinute: 0)
        ]

        XCTAssertEqual(self.project(slots).days[0].blocks.map(\.id), ["early", "mid", "late"])
    }

    // MARK: - Helpers

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 8))!
    }

    private func courseSlot(
        id: String,
        courseId: String,
        weekday: Int,
        recurrence: WeeklyRecurrence?
    ) -> ScheduleSlot {
        ScheduleSlot(
            id: id,
            orgId: "dev",
            origin: .course(courseId: courseId),
            title: "Vorlesung",
            description: nil,
            weekday: weekday,
            start: TimeOfDay(hour: 8, minute: 15)!,
            end: TimeOfDay(hour: 9, minute: 45)!,
            recurrence: recurrence,
            locations: ["Hörsaal 3"]
        )
    }

    private func personalSlot(
        id: String,
        weekday: Int,
        hour: Int,
        minute: Int,
        end: Int,
        endMinute: Int
    ) -> ScheduleSlot {
        ScheduleSlot(
            id: id,
            orgId: "dev",
            origin: .personal,
            title: "Personal-\(id)",
            description: nil,
            weekday: weekday,
            start: TimeOfDay(hour: hour, minute: minute)!,
            end: TimeOfDay(hour: end, minute: endMinute)!
        )
    }

    // MARK: - Displayed length

    /// A short block grows to stay readable, but never into the next one.
    func test_displayedMinutes_growAShortBlockUpToTheNextOne() {
        func block(_ id: String, _ start: Int, _ end: Int) -> ScheduleWeekRenderModel.Block {
            .init(
                id: id, title: id, location: nil, startMinutes: start, endMinutes: end,
                colorGroup: nil, voiceOverLabel: id
            )
        }
        let short = block("short", 0, 15), next = block("next", 25, 45), last = block("last", 60, 180)
        let day = ScheduleWeekRenderModel.DayColumn(
            weekday: 1, dayShort: "Mo", isToday: false, blocks: [short, next, last]
        )

        XCTAssertEqual(day.displayedMinutes(of: short, atLeast: 36), 25)
        XCTAssertEqual(day.displayedMinutes(of: next, atLeast: 30), 30)
        XCTAssertEqual(day.displayedMinutes(of: last, atLeast: 36), 120)
    }
}
