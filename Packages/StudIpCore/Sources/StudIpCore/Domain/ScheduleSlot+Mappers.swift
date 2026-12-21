//
// ScheduleSlot+Mappers.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Mappers from the JSON:API resources (ScheduleEntryResource and
// SeminarCycleDateResource) into the unified ScheduleSlot domain type.
//

import Foundation

public extension ScheduleSlot {
    /// Maps a personal `schedule-entries` resource to a ScheduleSlot
    /// with Origin/personal.
    static func from(
        personalResource resource: ScheduleEntryResource,
        orgId: String
    ) -> ScheduleSlot {
        ScheduleSlot(
            id: resource.id,
            orgId: orgId,
            origin: .personal,
            title: resource.title,
            description: resource.description?.nonEmptyTrimmed,
            weekday: resource.weekday,
            start: resource.start,
            end: resource.end,
            recurrence: nil,
            locations: [],
            colorHex: resource.color?.nonEmptyTrimmed
        )
    }

    /// Maps a course-bound `seminar-cycle-dates` resource to a
    /// ScheduleSlot with Origin/course(courseId:).
    ///
    /// `courseId` must be passed by the caller – it lives in the
    /// `relationships.owner` relation of the JSON:API document, which the
    /// generic decoder does not automatically inject into the resource type.
    /// On `nil`/empty we skip the cycle (domain contract requires a course
    /// reference).
    static func from(
        courseCycleResource resource: SeminarCycleDateResource,
        orgId: String,
        courseId: String?
    ) -> ScheduleSlot? {
        guard let courseId, courseId.isNotEmpty else { return nil }
        guard resource.recurrence.freq == "WEEKLY" else { return nil }

        let recurrence = WeeklyRecurrence(
            interval: max(1, resource.recurrence.interval),
            dtstart: resource.recurrence.dtstart,
            until: resource.recurrence.until,
            exdates: resource.recurrence.exdates
        )

        return ScheduleSlot(
            id: resource.id,
            orgId: orgId,
            origin: .course(courseId: courseId),
            title: resource.title,
            description: resource.description?.nonEmptyTrimmed,
            weekday: resource.weekday,
            start: resource.start,
            end: resource.end,
            recurrence: recurrence,
            locations: resource.locations.compactMap(\.nonEmptyTrimmed),
            colorHex: nil
        )
    }
}

private extension String {
    /// `nil` if empty after trimming; otherwise the trimmed string.
    var nonEmptyTrimmed: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
