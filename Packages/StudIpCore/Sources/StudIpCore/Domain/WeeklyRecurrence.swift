//
// WeeklyRecurrence.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// RRULE-light for `seminar-cycle-dates`.
//
// Stud.IP delivers an iCal-RRULE-like block in
// `seminar-cycle-dates.attributes.recurrence`:
// {
// "FREQ": "WEEKLY",
// "INTERVAL": 1, // 1 = weekly, 2 = biweekly
// "DTSTART": "2026-04-15T08:15:00+02:00",
// "UNTIL": "2026-07-12T09:45:00+02:00",
// "EXDATES": ["2026-05-01T08:15:00+02:00", …] // optional
// }
//
// We accept `FREQ=WEEKLY` only – Stud.IP `seminar-cycle-dates` have no
// structural alternatives. For deviating values the decoder returns
// `nil` (defensive; no crash).
//
// expand(into:calendar:) materializes the recurrence into concrete
// calendar dates within a week range – the UI needs this to render
// the week view.
//

import Foundation

/// Weekly recurrence spec (Stud.IP `seminar-cycle-dates` RRULE).
public struct WeeklyRecurrence: Hashable, Sendable, Codable {
    /// Week interval. `1` = every week, `2` = every other, etc.
    /// Stud.IP `seminar-cycle-dates` typically send `1` or `2`.
    public let interval: Int

    /// First date in the series (with weekday + time + date + timezone).
    /// Usually lies within the first lecture week of the semester.
    public let dtstart: Date

    /// Last possible date in the series (end of semester).
    public let until: Date

    /// Exceptions – e.g. holidays during the lecture period. The Stud.IP
    /// server delivers these explicitly per cycle because they can be
    /// course-specific (exam reschedules etc.).
    public let exdates: [Date]

    /// Creates a weekly recurrence.
    public init(
        interval: Int,
        dtstart: Date,
        until: Date,
        exdates: [Date] = []
    ) {
        self.interval = interval
        self.dtstart = dtstart
        self.until = until
        self.exdates = exdates
    }

    /// Materializes concrete dates of the series within the `requestedWeek`
    /// interval. Returns one `Date` value per hit (with the DTSTART time
    /// component). For multiple hits (e.g. `requestedWeek` covers two
    /// weeks) sorted ascending by date.
    ///
    /// **Algorithm** (linear in the number of weeks between DTSTART and
    /// UNTIL – typically ~15 for a semester):
    /// 1. Iterate weekly dates starting at DTSTART, +`interval * 7` days
    /// per step.
    /// 2. Stop when the next date is > UNTIL.
    /// 3. Per date: skip on EXDATE match (date-precise, time component
    /// from DTSTART).
    /// 4. Skip if not in the `requestedWeek` interval.
    public func expand(
        into requestedWeek: Range<Date>,
        calendar: Calendar = .current
    ) -> [Date] {
        guard self.interval >= 1 else { return [] }

        var occurrences: [Date] = []
        var cursor = self.dtstart
        let exdateDays = Set(exdates.map { calendar.startOfDay(for: $0) })
        // Only iterate up to the visible window's end – never to `until`, which a
        // hostile/buggy server could set years ahead (DoS on the main actor).
        // Plus a hard step cap as a backstop.
        let endBound = min(self.until, requestedWeek.upperBound)
        var steps = 0
        let maxSteps = 600

        while cursor <= endBound, steps < maxSteps {
            let cursorDay = calendar.startOfDay(for: cursor)
            if exdateDays.contains(cursorDay) == false, requestedWeek.contains(cursor) {
                occurrences.append(cursor)
            }
            // Calendar-day arithmetic (not a fixed 604800 s step) so weekly
            // events keep their wall-clock time across DST transitions.
            guard let next = calendar.date(byAdding: .day, value: interval * 7, to: cursor) else { break }
            cursor = next
            steps += 1
        }

        return occurrences
    }
}
