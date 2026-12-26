//
// ScheduleWeekRenderModel.swift
// StudIpCore / Schedule
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Render model for the weekly timetable: a Mon–Fri (plus weekend) template of the
// recurring slots of one semester – no concrete dates.
//
// This model is **purely presentation-oriented** (no domain fields like
// `ScheduleSlot` refs or API datatypes) and platform-neutral.
// The app layer (ScheduleWeekView) consumes it 1:1; the
// projection from the domain records (ScheduleSlot, Course)
// lives in ScheduleWeekProjection –
// testable as a pure function without UI dependencies.
//
// The model lives in `StudIpCore` rather than in the view file, so
// projection tests can run in the SPM test lane.
//

import Foundation

/// Pure layout data model for the weekly view.
public struct ScheduleWeekRenderModel: Equatable, Sendable {
    /// Load state of the week's data.
    public enum LoadState: Equatable, Sendable {
        case loading
        case loaded
        case error(messageKey: String)
    }

    /// Loading state of the week view.
    public let state: LoadState

    /// Columns Mon..Fri, plus Sat/Sun when a slot falls on them.
    /// Order: Mon (weekday=1) → Sun (7).
    public let days: [DayColumn]

    /// First hour shown on the grid (8 unless a slot starts earlier).
    public let firstHour: Int

    /// Hour the grid ends at (20 unless a slot ends later; at most 24).
    public let lastHour: Int

    /// Minutes between ``firstHour`` and ``lastHour``.
    public var totalMinutes: Int {
        (self.lastHour - self.firstHour) * 60
    }

    /// Creates a render model for the timetable.
    public init(state: LoadState, days: [DayColumn], firstHour: Int = 8, lastHour: Int = 20) {
        self.state = state
        self.days = days
        self.firstHour = firstHour
        self.lastHour = max(firstHour + 1, lastHour)
    }

    /// One weekday column of the week grid.
    public struct DayColumn: Equatable, Identifiable, Sendable {
        /// Weekday position 1..7 (Mon=1, Tue=2, …, Sun=7).
        public let weekday: Int

        /// Pre-localized weekday short form ("Mo", "Di", …).
        public let dayShort: String

        /// `true` if today is this weekday (subtle header highlight).
        public let isToday: Bool

        /// Slots of this day, sorted by start time ascending.
        public let blocks: [Block]

        /// Stable identity: the weekday position.
        public var id: Int {
            self.weekday
        }

        /// Creates a day column.
        public init(
            weekday: Int,
            dayShort: String,
            isToday: Bool,
            blocks: [Block]
        ) {
            self.weekday = weekday
            self.dayShort = dayShort
            self.isToday = isToday
            self.blocks = blocks
        }

        /// Minutes `block` takes up on the grid: its length, or `minimum`
        /// for a shorter one as far as the next block leaves the room.
        public func displayedMinutes(of block: Block, atLeast minimum: Int) -> Int {
            let nextStart = self.blocks
                .filter { $0.id != block.id && $0.startMinutes >= block.endMinutes }
                .map(\.startMinutes).min() ?? .max
            return max(block.durationMinutes, min(minimum, nextStart - block.startMinutes))
        }
    }

    /// One slot rendered as a block in a day column.
    public struct Block: Equatable, Identifiable, Sendable {
        /// Stable block identifier.
        public let id: String

        /// Course reference for course-bound slots. `nil` for personal
        /// schedule entries (Stud.IP `schedule-entries`). The UI uses
        /// this to resolve a tap on the slot to the matching event /
        /// course detail screen.
        public let courseId: String?

        /// Display title.
        public let title: String

        /// Optional room info.
        public let location: String?

        /// Minutes since the grid start (``ScheduleWeekRenderModel/firstHour``).
        public let startMinutes: Int

        /// Minutes since the grid start; never before ``startMinutes``.
        public let endMinutes: Int

        /// Stud.IP colour group (0..8); `nil` renders in the brand colour.
        public let colorGroup: Int?

        /// Recurrence interval in weeks: 1 = weekly, 2 = every other week, …
        public let weekInterval: Int

        /// Pre-generated VoiceOver label.
        public let voiceOverLabel: String

        /// Position among blocks that overlap in time, 0 = leftmost.
        public internal(set) var lane: Int

        /// Number of blocks side by side at this place; 1 without overlap.
        public internal(set) var laneCount: Int

        /// Creates a block.
        public init(
            id: String,
            courseId: String? = nil,
            title: String,
            location: String?,
            startMinutes: Int,
            endMinutes: Int,
            colorGroup: Int?,
            weekInterval: Int = 1,
            voiceOverLabel: String,
            lane: Int = 0,
            laneCount: Int = 1
        ) {
            self.id = id
            self.courseId = courseId
            self.title = title
            self.location = location
            self.startMinutes = startMinutes
            self.endMinutes = endMinutes
            self.colorGroup = colorGroup
            self.weekInterval = weekInterval
            self.voiceOverLabel = voiceOverLabel
            self.lane = lane
            self.laneCount = laneCount
        }

        /// Block length in minutes; never negative.
        public var durationMinutes: Int {
            max(0, self.endMinutes - self.startMinutes)
        }
    }
}
