//
// NextEventEntry.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Timeline entry for the NextEventWidget. Carries only the
// next event(s) at display time. The provider typically emits 24 entries
// per day (one per hour) so the system has the correct "current" display
// without re-refreshing.
//

import Foundation
import WidgetKit

struct NextEventEntry: TimelineEntry {
    let date: Date
    /// Events still running or upcoming today from `date`. Sorted by
    /// `start asc`. Empty = "no events today".
    let upcomingEvents: [WidgetEventSnapshot]

    /// `true` if the shared cache is older than 24 h (background sync has
    /// not refreshed for a long time). The widget then shows a "refresh
    /// data" placeholder instead of stale events.
    let isStale: Bool

    var nextEvent: WidgetEventSnapshot? {
        self.upcomingEvents.first
    }

    static func placeholder(at date: Date = Date()) -> NextEventEntry {
        NextEventEntry(date: date, upcomingEvents: [], isStale: false)
    }

    static func sample(at date: Date = Date()) -> NextEventEntry {
        let now = date
        let event1 = WidgetEventSnapshot(
            courseTitle: "Lineare Algebra II",
            startDate: now.addingTimeInterval(45 * 60),
            endDate: now.addingTimeInterval(45 * 60 + 90 * 60),
            location: "F303",
            colorGroup: 3
        )
        let event2 = WidgetEventSnapshot(
            courseTitle: "Theoretische Informatik",
            startDate: now.addingTimeInterval(4 * 3_600),
            endDate: now.addingTimeInterval(4 * 3_600 + 90 * 60),
            location: "G014",
            colorGroup: 7
        )
        let event3 = WidgetEventSnapshot(
            courseTitle: "Software Engineering",
            startDate: now.addingTimeInterval(7 * 3_600),
            endDate: now.addingTimeInterval(7 * 3_600 + 90 * 60),
            location: "1132 - 502",
            colorGroup: 1
        )
        return NextEventEntry(
            date: now,
            upcomingEvents: [event1, event2, event3],
            isStale: false
        )
    }
}
