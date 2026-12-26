// ScheduleWeekProjectionPropertyTests.swift
// StudIpCoreTests / Schedule
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// The timetable must show every slot it is given. A fixed Mon–Fri, 8–20
// grid silently dropped Saturday slots and clamped early or late ones
// onto the grid edge; these properties run random slot sets
// over the whole week and the whole day and check that each slot lands
// exactly once, in its weekday column, at its own time.

@testable import StudIpCore
import XCTest

final class ScheduleWeekProjectionPropertyTests: StudIpTestCase {
    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return cal
    }()

    private static let configuration = ScheduleWeekProjection.Configuration(
        courseColorLookup: { _ in nil },
        voiceOverFormat: "%1$@, %2$@ bis %3$@, %4$@",
        weekdayShortSymbols: ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    )

    // MARK: - Properties

    func test_property_everySlotIsPlacedOnceInItsColumnAtItsTime() {
        self.forAll(cases: 100) { rng, label in
            let slots = self.randomSlots(using: &rng)
            let model = self.project(slots, today: self.randomDay(using: &rng))

            let placed = model.days.flatMap { day in day.blocks.map { (day.weekday, $0) } }
            XCTAssertEqual(placed.count, slots.count, label)
            for slot in slots {
                let matches = placed.filter { $0.1.id == slot.id }
                guard matches.count == 1, let (column, block) = matches.first else {
                    XCTFail("\(label): \(slot.id) placed \(matches.count) times")
                    continue
                }
                XCTAssertEqual(column, ScheduleWeekProjection.position(ofWeekday: slot.weekday), label)
                let start = model.firstHour * 60 + block.startMinutes
                XCTAssertEqual(start, slot.start.minutesSinceMidnight, "\(label) \(slot.id)")
                if slot.end >= slot.start {
                    XCTAssertEqual(model.firstHour * 60 + block.endMinutes, slot.end.minutesSinceMidnight, label)
                }
                XCTAssertGreaterThanOrEqual(block.startMinutes, 0, label)
                XCTAssertGreaterThanOrEqual(block.endMinutes, block.startMinutes, label)
                XCTAssertLessThanOrEqual(block.endMinutes, model.totalMinutes, label)
            }
        }
    }

    func test_property_noSlotCoversAnother() {
        self.forAll(cases: 100) { rng, label in
            let model = self.project(self.randomSlots(using: &rng), today: self.randomDay(using: &rng))
            for blocks in model.days.map(\.blocks) {
                for (index, first) in blocks.enumerated() {
                    XCTAssertTrue((0 ..< first.laneCount).contains(first.lane), "\(label) \(first.id)")
                    for second in blocks.dropFirst(index + 1)
                        where second.startMinutes < max(first.endMinutes, first.startMinutes + 1) {
                        XCTAssertEqual(first.laneCount, second.laneCount, "\(label) \(first.id)/\(second.id)")
                        XCTAssertNotEqual(first.lane, second.lane, "\(label) \(first.id)/\(second.id)")
                    }
                }
            }
        }
    }

    func test_property_columnsAreWeekdaysPlusUsedWeekendDays_inOrder() {
        self.forAll(cases: 100) { rng, label in
            let slots = self.randomSlots(using: &rng)
            let model = self.project(slots, today: self.randomDay(using: &rng))
            let used = Set(slots.map { ScheduleWeekProjection.position(ofWeekday: $0.weekday) })

            XCTAssertEqual(model.days.map(\.weekday), (1 ... 7).filter { $0 <= 5 || used.contains($0) }, label)
            XCTAssertLessThanOrEqual(model.days.count(where: \.isToday), 1, label)
            XCTAssertLessThanOrEqual(model.firstHour, ScheduleWeekProjection.gridFirstHour, label)
            XCTAssertGreaterThanOrEqual(model.lastHour, ScheduleWeekProjection.gridLastHour, label)
            XCTAssertLessThanOrEqual(model.lastHour, 24, label)
            for day in model.days {
                let starts = day.blocks.map(\.startMinutes)
                XCTAssertEqual(starts, starts.sorted(), label)
            }
        }
    }

    // MARK: - Examples the properties generalize

    func test_saturdaySlot_getsASaturdayColumn() {
        let model = self.project([self.slot(id: "sat", weekday: 6, from: (9, 0), to: (12, 0))])

        XCTAssertEqual(model.days.map(\.weekday), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(model.days.last?.dayShort, "Sa")
        XCTAssertEqual(model.days.last?.blocks.map(\.id), ["sat"])
    }

    func test_sundaySlot_isTheLastColumn() {
        let model = self.project([self.slot(id: "sun", weekday: 0, from: (10, 0), to: (11, 0))])

        XCTAssertEqual(model.days.map(\.weekday), [1, 2, 3, 4, 5, 7])
        XCTAssertEqual(model.days.last?.dayShort, "So")
    }

    func test_earlyAndLateSlots_widenTheGridInsteadOfBeingClamped() {
        let model = self.project([
            self.slot(id: "early", weekday: 1, from: (7, 15), to: (8, 45)),
            self.slot(id: "late", weekday: 2, from: (19, 0), to: (21, 30))
        ])

        XCTAssertEqual(model.firstHour, 7)
        XCTAssertEqual(model.lastHour, 22)
        XCTAssertEqual(model.days[0].blocks.first?.startMinutes, 15)
        XCTAssertEqual(model.days[1].blocks.first?.endMinutes, (21 - 7) * 60 + 30)
    }

    /// Two courses in alternating weeks share a slot; the next one starts
    /// when they end and keeps the full width.
    func test_overlappingSlots_standSideBySide() {
        let model = self.project([
            self.slot(id: "a", weekday: 1, from: (10, 0), to: (12, 0)),
            self.slot(id: "b", weekday: 1, from: (10, 0), to: (12, 0)),
            self.slot(id: "c", weekday: 1, from: (12, 0), to: (14, 0))
        ])

        let blocks = model.days[0].blocks
        XCTAssertEqual(blocks.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(blocks.map(\.lane), [0, 1, 0])
        XCTAssertEqual(blocks.map(\.laneCount), [2, 2, 1])
    }

    func test_defaultGridStaysEightToTwenty() {
        let model = self.project([self.slot(id: "a", weekday: 3, from: (10, 0), to: (12, 0))])

        XCTAssertEqual(model.firstHour, 8)
        XCTAssertEqual(model.lastHour, 20)
    }

    // MARK: - Helpers

    private func project(_ slots: [ScheduleSlot], today: Date = Date(timeIntervalSince1970: 1_789_000_000))
        -> ScheduleWeekRenderModel {
        ScheduleWeekProjection.project(
            slots: slots,
            today: today,
            calendar: Self.calendar,
            configuration: Self.configuration
        )
    }

    private func randomDay(using rng: inout SeededGenerator) -> Date {
        Date(timeIntervalSince1970: 1_789_000_000 + Double(Int.random(in: 0 ..< 7, using: &rng)) * 86_400)
    }

    private func randomSlots(using rng: inout SeededGenerator) -> [ScheduleSlot] {
        (0 ..< Int.random(in: 0 ... 12, using: &rng)).map { index in
            let start = self.randomTime(using: &rng)
            // Mostly well-formed, sometimes reversed like bad server data.
            let end = rng.chance(0.9)
                ? TimeOfDay(minutesSinceMidnight: min(23 * 60 + 59, start.minutesSinceMidnight + Int.random(
                    in: 0 ... 300,
                    using: &rng
                )))
                : self.randomTime(using: &rng)
            return ScheduleSlot(
                id: "s\(index)",
                orgId: "dev",
                origin: rng.chance(0.5) ? .personal : .course(courseId: "c\(index % 3)"),
                title: "Slot \(index)",
                description: nil,
                weekday: Int.random(in: 0 ... 6, using: &rng),
                start: start,
                end: end,
                locations: []
            )
        }
    }

    private func randomTime(using rng: inout SeededGenerator) -> TimeOfDay {
        TimeOfDay(minutesSinceMidnight: Int.random(in: 0 ..< 24 * 60, using: &rng))
    }

    private func slot(id: String, weekday: Int, from: (Int, Int), to: (Int, Int)) -> ScheduleSlot {
        ScheduleSlot(
            id: id,
            orgId: "dev",
            origin: .personal,
            title: id,
            description: nil,
            weekday: weekday,
            start: TimeOfDay(minutesSinceMidnight: from.0 * 60 + from.1),
            end: TimeOfDay(minutesSinceMidnight: to.0 * 60 + to.1)
        )
    }
}

private extension TimeOfDay {
    init(minutesSinceMidnight minutes: Int) {
        // The generators only produce 0 ..< 1440, which is always valid.
        self = TimeOfDay(hour: minutes / 60, minute: minutes % 60) ?? .midnight
    }
}
