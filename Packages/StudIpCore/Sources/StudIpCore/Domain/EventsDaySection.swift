//
//  EventsDaySection.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Day-grouped slice of the events timeline. Pure domain type so the
//  grouping and time-split rules can be unit-tested without involving
//  any view-model.
//

import Foundation

/// A day section of the events timeline.
public struct EventsDaySection: Identifiable, Equatable, Sendable {
    /// Day key (`yyyy-MM-dd`) – also the ID for `Identifiable`.
    public let id: String

    /// Anchor date (00:00 local).
    public let day: Date

    /// Sorted events of the day.
    public let events: [Event]

    /// Heuristic for the section label.
    public enum DayBucket: Equatable, Sendable {
        case today
        case tomorrow
        case yesterday
        case other
    }

    /// Relative-day bucket used for the section label.
    public let bucket: DayBucket

    /// Creates a day section.
    public init(id: String, day: Date, events: [Event], bucket: DayBucket) {
        self.id = id
        self.day = day
        self.events = events
        self.bucket = bucket
    }

    /// Groups a flat event list into day sections (local time zone).
    /// Stably sorted: days ascending, events within the day ascending by
    /// `start`.
    public static func grouping(
        _ events: [Event],
        relativeTo now: Date = Date(),
        in calendar: Calendar = .current
    ) -> [EventsDaySection] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        // `day` is midnight in the calendar's zone; in GMT it would name the
        // day before.
        formatter.timeZone = calendar.timeZone

        let groups = Dictionary(grouping: events) { event in
            calendar.startOfDay(for: event.start)
        }
        let sortedDays = groups.keys.sorted()

        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today

        return sortedDays.map { day in
            let dayEvents = (groups[day] ?? []).sorted { $0.start < $1.start }
            let bucket: DayBucket = switch day {
            case today: .today
            case tomorrow: .tomorrow
            case yesterday: .yesterday
            default: .other
            }
            let id = formatter.string(from: day)
            return EventsDaySection(id: id, day: day, events: dayEvents, bucket: bucket)
        }
    }

    /// Splits a flat list of day sections into future-or-ongoing and past
    /// buckets relative to `now`. Future sections keep their original day
    /// order; past sections are returned most-recent-first so an opt-in
    /// "show past" toggle reads naturally from the bottom up.
    ///
    /// Section ids are suffixed (`::future` / `::past`) so the same logical
    /// day can appear in both buckets without clashing as a SwiftUI list
    /// identifier.
    public static func splitByTime(
        _ allSections: [EventsDaySection],
        now: Date
    ) -> (future: [EventsDaySection], past: [EventsDaySection]) {
        var future: [EventsDaySection] = []
        var past: [EventsDaySection] = []
        for section in allSections {
            let futureEvents = section.events.filter { $0.end >= now }
            let pastEvents = section.events.filter { $0.end < now }
            if futureEvents.isEmpty == false {
                future.append(EventsDaySection(
                    id: section.id + "::future",
                    day: section.day,
                    events: futureEvents,
                    bucket: section.bucket
                ))
            }
            if pastEvents.isEmpty == false {
                past.append(EventsDaySection(
                    id: section.id + "::past",
                    day: section.day,
                    events: pastEvents,
                    bucket: section.bucket
                ))
            }
        }
        past.sort { $0.day > $1.day }
        return (future, past)
    }
}
