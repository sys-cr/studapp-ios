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
}
