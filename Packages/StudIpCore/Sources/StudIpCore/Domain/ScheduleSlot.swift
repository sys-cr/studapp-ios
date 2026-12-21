//
// ScheduleSlot.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Domain type for a weekly recurring calendar block in the schedule.
//
// Stud.IP delivers via `GET /users/{id}/schedule` a **heterogeneous**
// `data` array with two resource types:
// - `schedule-entries` – the user's personal block entries
// (free-form, no course reference)
// - `seminar-cycle-dates` – course-bound recurring dates from the
// course plan (with RRULE-light)
//
// Both model the same user use case "weekly at time X to Y on weekday
// Z with title A". We unite them into a single ScheduleSlot domain
// type with ScheduleSlot/Origin discriminator. This lets the UI layer
// render uniformly and only check origin at a few places (color,
// description, locations).
//

import Foundation

/// A weekly schedule block.
public struct ScheduleSlot: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id`. Unique within the org – the `Origin` makes it clear
    /// whether the id refers to `schedule-entries` or `seminar-cycle-dates`.
    public let id: String

    /// Institution slug (tenant isolation).
    public let orgId: String

    /// Source: personal or course-bound.
    public let origin: Origin

    /// Display title. For `.course`, Stud.IP composes `<number> <name>`.
    public let title: String

    /// Optional free description. For personal blocks set by the user;
    /// for course cycles from Stud.IP's cycle description field.
    public let description: String?

    /// Weekday (0 = Sunday, 1 = Monday, …, 6 = Saturday – ICU convention,
    /// matching `Calendar.component(.weekday)` in Swift). The Stud.IP
    /// server also delivers 0–6 with the same meaning.
    public let weekday: Int

    /// Start time. The Stud.IP server delivers `"HH:mm"`, which we
    /// normalize to TimeOfDay.
    public let start: TimeOfDay

    /// End time (≥ `start`).
    public let end: TimeOfDay

    /// Optional recurrence specification. **Only** populated for
    /// `.course` origin (Stud.IP's `recurrence` block in
    /// `seminar-cycle-dates`). Personal slots are implicitly
    /// `FREQ=WEEKLY; INTERVAL=1` without UNTIL.
    public let recurrence: WeeklyRecurrence?

    /// Rooms / locations. **Only** for `.course` origin (Stud.IP's
    /// `locations` array). Empty for personal slots.
    public let locations: [String]

    /// Optional hex color code (without `#`), only for personal slots
    /// (Stud.IP `schedule-entries.color`). Course slots inherit color
    /// from the course (see Course/colorIndex in the UI layer).
    public let colorHex: String?

    /// Source of the slot – determines which optional fields are populated
    /// and how the UI renders it.
    public enum Origin: Hashable, Sendable, Codable {
        /// Personal block of the user (Stud.IP `schedule-entries`).
        case personal

        /// Course-bound cycle date (Stud.IP `seminar-cycle-dates`).
        /// Carries the `courseId` so the UI can establish the course
        /// reference (color, drill-down).
        case course(courseId: String)

        /// `true` if the origin is course-bound.
        public var isCourse: Bool {
            if case .course = self { return true }
            return false
        }

        /// Course ID when the origin is course-bound.
        public var courseId: String? {
            if case let .course(id) = self { return id }
            return nil
        }
    }

    /// Creates a schedule slot.
    public init(
        id: String,
        orgId: String,
        origin: Origin,
        title: String,
        description: String? = nil,
        weekday: Int,
        start: TimeOfDay,
        end: TimeOfDay,
        recurrence: WeeklyRecurrence? = nil,
        locations: [String] = [],
        colorHex: String? = nil
    ) {
        self.id = id
        self.orgId = orgId
        self.origin = origin
        self.title = title
        self.description = description
        self.weekday = weekday
        self.start = start
        self.end = end
        self.recurrence = recurrence
        self.locations = locations
        self.colorHex = colorHex
    }
}
