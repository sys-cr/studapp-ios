//
//  ScheduleWeekProjection.swift
//  StudIpCore / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pure-function projection from domain records (``ScheduleSlot``,
//  an optional course-color map) onto the ``ScheduleWeekRenderModel``.
//
//  The timetable is a weekly template, not a calendar week: every
//  recurring slot of the loaded semester shows in its weekday/time
//  cell, independent of dates, recurrence range or exceptions. Dated
//  appointments belong to the events list.
//
//  Intentionally lives in `StudIpCore`, not in the app target – testable
//  in the SPM test run, no UI or concurrency dependencies.
//

import Foundation

/// Pure projection of schedule slots onto the weekly timetable template.
public enum ScheduleWeekProjection {
    /// Per-slot configuration supplied by the projection caller – e.g.
    /// the course color from the course cache or a localized
    /// VoiceOver format.
    public struct Configuration: Sendable {
        /// Returns the Stud.IP colour group (0..8) for a course-bound
        /// slot, `nil` while it is not known. Personal slots ignore this
        /// and use `colorGroupForPersonalSlots`.
        public let courseColorLookup: @Sendable (_ courseId: String) -> Int?

        /// Colour group for personal slots (`Origin/personal`). Default
        /// `nil` renders them in the brand colour.
        public let colorGroupForPersonalSlots: Int?

        /// Localized format pattern for the VoiceOver label, e.g.
        /// `"%1$@, %2$@ bis %3$@, %4$@"` (de) or
        /// `"%1$@, %2$@ to %3$@, %4$@"` (en).
        /// Arguments: 1 = weekday, 2 = start, 3 = end,
        /// 4 = title with optional location.
        public let voiceOverFormat: String

        /// Short weekday symbols, Monday first (Mon..Sun; a list of five
        /// covers Mon..Fri and the weekend falls back to "Sa"/"So").
        public let weekdayShortSymbols: [String]

        /// Creates a timetable configuration.
        public init(
            courseColorLookup: @escaping @Sendable (_ courseId: String) -> Int?,
            colorGroupForPersonalSlots: Int? = nil,
            voiceOverFormat: String,
            weekdayShortSymbols: [String]
        ) {
            self.courseColorLookup = courseColorLookup
            self.colorGroupForPersonalSlots = colorGroupForPersonalSlots
            self.voiceOverFormat = voiceOverFormat
            self.weekdayShortSymbols = weekdayShortSymbols
        }
    }

    /// Projects a slot list onto the weekly timetable template.
    ///
    /// - Parameters:
    ///   - slots: The slots of one semester plus the personal entries.
    ///   - today: Only used to highlight today's weekday column.
    ///   - calendar: Calendar that resolves the weekday of `today`.
    ///   - configuration: Localization and color-lookup config.
    public static func project(
        slots: [ScheduleSlot],
        today: Date,
        calendar: Calendar,
        configuration: Configuration
    ) -> ScheduleWeekRenderModel {
        // Apple weekday: 1 = Sun … 7 = Sat → timetable position 1 = Mon … 7 = Sun.
        let todayPosition = self.position(ofWeekday: calendar.component(.weekday, from: today) - 1)
        let hours = self.visibleHours(for: slots)
        // Mon–Fri always; Saturday and Sunday only when something happens
        // there. A fixed Mon–Fri grid would drop every weekend slot
        // (block courses, weekend seminars).
        let positions = (1 ... 7).filter { position in
            position <= 5 || slots.contains { self.position(ofWeekday: $0.weekday) == position }
        }
        let days = positions.map { position in
            let weekdayShort = self.weekdaySymbol(at: position - 1, symbols: configuration.weekdayShortSymbols)
            let blocks = slots
                .filter { self.position(ofWeekday: $0.weekday) == position }
                .map {
                    self.buildBlock(
                        slot: $0,
                        weekdayShort: weekdayShort,
                        firstHour: hours.lowerBound,
                        configuration: configuration
                    )
                }
                .sorted { ($0.startMinutes, $0.id) < ($1.startMinutes, $1.id) }
            return ScheduleWeekRenderModel.DayColumn(
                weekday: position,
                dayShort: weekdayShort,
                isToday: position == todayPosition,
                blocks: self.sideBySide(blocks)
            )
        }
        return ScheduleWeekRenderModel(
            state: .loaded,
            days: days,
            firstHour: hours.lowerBound,
            lastHour: hours.upperBound
        )
    }

    /// Timetable column of a slot weekday (0 = Sunday … 6 = Saturday, the
    /// Stud.IP convention): Monday is 1, Sunday is 7. Out-of-range values
    /// wrap instead of vanishing.
    static func position(ofWeekday weekday: Int) -> Int {
        let normalized = ((weekday % 7) + 7) % 7
        return normalized == 0 ? 7 : normalized
    }

    /// Hour range of the grid: the usual 8–20, widened to whole hours so
    /// that every slot fits. Early lab sessions and evening seminars used
    /// to be clamped onto the grid edge and became invisible slivers.
    static func visibleHours(for slots: [ScheduleSlot]) -> ClosedRange<Int> {
        var first = self.gridFirstHour
        var last = self.gridLastHour
        for slot in slots {
            let lower = min(slot.start, slot.end)
            let upper = max(slot.start, slot.end)
            first = min(first, lower.hour)
            last = max(last, upper.minute > 0 ? upper.hour + 1 : upper.hour)
        }
        return first ... min(24, last)
    }

    // MARK: - Block builder

    private static func buildBlock(
        slot: ScheduleSlot,
        weekdayShort: String,
        firstHour: Int,
        configuration: Configuration
    ) -> ScheduleWeekRenderModel.Block {
        // colorGroup resolution per slot. Priority:
        //   1. Colour group from `course-memberships.group` (0–8) via
        //      `configuration.courseColorLookup`.
        //   2. While that is unknown, a deterministic hash fallback from
        //      `courseId` onto 1–8, so slots get distinct colours per course.
        //   3. Personal slots (without courseId) use
        //      `colorGroupForPersonalSlots` (`nil` = brand).
        let colorGroup: Int? = switch slot.origin {
        case .personal:
            configuration.colorGroupForPersonalSlots
        case let .course(courseId):
            configuration.courseColorLookup(courseId)
                ?? Self.deterministicColorGroup(forCourseId: courseId)
        }

        let location = slot.locations.first
        // Stud.IP composes `slot.title` as `<Type>: <Code> <Name>`.
        // For display, ``EventTitleCleaner`` strips the internal
        // code – students know their courses by name.
        let title = EventTitleCleaner.clean(slot.title)
        let titleAndLocation = location.map { $0.isNotEmpty ? "\(title), \($0)" : title } ?? title

        return ScheduleWeekRenderModel.Block(
            id: slot.id,
            courseId: slot.origin.courseId,
            title: title,
            location: location,
            // A reversed slot (bad server data) still shows, as a zero-length
            // block at its start, instead of disappearing.
            startMinutes: self.minutes(slot.start, since: firstHour),
            endMinutes: max(self.minutes(slot.start, since: firstHour), self.minutes(slot.end, since: firstHour)),
            colorGroup: colorGroup,
            weekInterval: max(1, slot.recurrence?.interval ?? 1),
            voiceOverLabel: String(
                format: configuration.voiceOverFormat,
                weekdayShort,
                slot.start.description,
                slot.end.description,
                titleAndLocation
            )
        )
    }

    // MARK: - Overlaps

    /// Gives blocks that overlap in time a lane each, so none covers another.
    /// Blocks connected through overlaps share one lane count. `blocks` must
    /// be sorted by start.
    static func sideBySide(_ blocks: [ScheduleWeekRenderModel.Block]) -> [ScheduleWeekRenderModel.Block] {
        var placed = blocks
        var groupStart = 0
        // End of the last block in each lane of the current group.
        var laneEnds: [Int] = []
        for index in placed.indices {
            let start = placed[index].startMinutes
            if laneEnds.allSatisfy({ $0 <= start }) {
                self.setLaneCount(laneEnds.count, in: &placed[groupStart ..< index])
                groupStart = index
                laneEnds = []
            }
            // A zero-length block still takes its place.
            let end = max(placed[index].endMinutes, start + 1)
            if let free = laneEnds.firstIndex(where: { $0 <= start }) {
                placed[index].lane = free
                laneEnds[free] = end
            } else {
                placed[index].lane = laneEnds.count
                laneEnds.append(end)
            }
        }
        self.setLaneCount(laneEnds.count, in: &placed[groupStart...])
        return placed
    }

    private static func setLaneCount(_ count: Int, in group: inout ArraySlice<ScheduleWeekRenderModel.Block>) {
        for index in group.indices {
            group[index].laneCount = count
        }
    }

    // MARK: - Helpers

    /// Default start of the grid; ``visibleHours(for:)`` widens it.
    static let gridFirstHour = 8

    /// Default end of the grid; ``visibleHours(for:)`` widens it.
    static let gridLastHour = 20

    static func minutes(_ time: TimeOfDay, since firstHour: Int) -> Int {
        (time.hour - firstHour) * 60 + time.minute
    }

    static func weekdaySymbol(at index: Int, symbols: [String]) -> String {
        guard symbols.indices.contains(index) else {
            return ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"][safe: index] ?? ""
        }
        return symbols[index]
    }

    /// Deterministic 1–8 mapping from a course UUID. Mirrors
    /// `StudAppColor.color(forCourseID:)` from `StudIpUI/DesignTokens`,
    /// but projects the index into 1–8 (a schedule slot carries
    /// `colorGroup: Int`; the UI maps 0 = brand, 1..8 = courseGroupColor,
    /// so we need 1..8, not 0).
    /// Used only as a fallback when the user hasn't picked a color
    /// in Stud.IP (`group == 0`).
    static func deterministicColorGroup(forCourseId courseId: String) -> Int {
        let hash = courseId.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return 1 + (abs(hash) % 8)
    }
}

// MARK: - Array safe index

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
