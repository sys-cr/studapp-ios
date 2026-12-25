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

    /// Up to `limit` events after ``nextEvent``.
    func followUpEvents(limit: Int) -> [WidgetEventSnapshot] {
        Array(self.upcomingEvents.dropFirst().prefix(limit))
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

// MARK: - Day of an event

extension NextEventEntry {
    enum Day: Equatable {
        case today
        case tomorrow
        case other
    }

    /// Day of `date` as seen from this entry. WidgetKit renders entries
    /// ahead of time, so the entry's date counts, not the clock.
    func day(of date: Date, calendar: Calendar = .current) -> Day {
        let entryDay = calendar.startOfDay(for: self.date)
        let eventDay = calendar.startOfDay(for: date)
        switch calendar.dateComponents([.day], from: entryDay, to: eventDay).day {
        case 0: return .today
        case 1: return .tomorrow
        default: return .other
        }
    }

    /// "Today" / "Tomorrow" / weekday with date.
    func dayLabel(_ date: Date) -> String {
        switch self.day(of: date) {
        case .today:
            return String(localized: "widget.next_event.day.today")
        case .tomorrow:
            return String(localized: "widget.next_event.day.tomorrow")
        case .other:
            let formatter = DateFormatter()
            formatter.setLocalizedDateFormatFromTemplate("EEEdM")
            return formatter.string(from: date)
        }
    }

    /// ``dayLabel(_:)``, or `nil` for the entry's own day, where the clock
    /// time says enough.
    func dayLabelUnlessToday(_ date: Date) -> String? {
        self.day(of: date) == .today ? nil : self.dayLabel(date)
    }

    /// `time` with the day in front unless `date` is on the entry's day.
    func withDay(_ time: String, of date: Date) -> String {
        [self.dayLabelUnlessToday(date), time].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Countdown

extension NextEventEntry {
    /// What the circular view shows in place of a clock time.
    enum Countdown: Equatable {
        case running
        /// Less than an hour ahead: the system counts down to the start.
        case minutes(until: Date)
        case hours(Int)
        /// A day or more ahead: the weekday tells more than the hours.
        case day(Date)
    }

    func countdown(to start: Date) -> Countdown {
        let interval = start.timeIntervalSince(self.date)
        if interval <= 0 { return .running }
        if interval <= 3_600 { return .minutes(until: start) }
        if interval < 24 * 3_600 { return .hours(Int(interval / 3_600)) }
        return .day(start)
    }
}
