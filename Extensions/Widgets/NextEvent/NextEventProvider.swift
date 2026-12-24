//
// NextEventProvider.swift
// StudAppWidgets (Extension-Target – NOT in Main-App-Target)
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// `TimelineProvider` for the NextEventWidget. Reads from the
// app-group cache (WidgetSharedStore) and generates a timeline for the
// next 6 h: one entry per hour plus one at each event's start and end, so
// an event that ended leaves the widget right away.
//
// Refresh strategy:
// - The provider gives iOS a `Timeline(policy:.after(nextRefresh))`,
// typically in 30 min – iOS then polls `getTimeline(...)` again.
// - Real data updates do NOT happen in this method; the main app writes
// the shared defaults after each schedule sync, and WidgetKit then
// reloads via `WidgetCenter.shared.reloadTimelines(ofKind:)`.
//
// Stale detection:
// The main app stamps `widget.last_write_at` with the start of the last
// successful sync. No stamp, or one older than 24 h, marks the entry stale;
// the widget then shows a "refresh data" placeholder instead of outdated
// events.
//

import Foundation
import WidgetKit

struct NextEventProvider: TimelineProvider {
    /// Called on the initial widget-gallery preview – must return fast,
    /// no I/O.
    func placeholder(in context: Context) -> NextEventEntry {
        NextEventEntry.placeholder()
    }

    /// Apple shows this snapshot when the widget gallery needs a
    /// rendered image. In the production snapshot we read real data;
    /// in the gallery preview we return `.sample(at:)`.
    func getSnapshot(in context: Context, completion: @escaping (NextEventEntry) -> Void) {
        if context.isPreview {
            completion(NextEventEntry.sample())
            return
        }
        completion(self.currentEntry(at: Date()))
    }

    /// Generates a timeline for the next 6 h: one entry per hour plus one
    /// at each event's start and end. iOS picks the "current" display from
    /// this.
    func getTimeline(in context: Context, completion: @escaping (Timeline<NextEventEntry>) -> Void) {
        let now = Date()
        let calendar = Calendar.current
        let dates = Self.entryDates(
            now: now,
            events: WidgetSharedStore.loadNextEvents(),
            horizon: 6 * 3_600,
            calendar: calendar
        )
        let entries = dates.map { self.currentEntry(at: $0) }
        let nextRefresh = calendar.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1_800)
        let timeline = Timeline(entries: entries, policy: .after(nextRefresh))
        completion(timeline)
    }

    // MARK: - Helpers

    /// Entry dates within `[now, now + horizon)`: `now`, every full hour
    /// offset from it, and each event's start and end plus one hour before
    /// its start, where the lock screen changes to a ticking countdown.
    /// Sorted and without duplicates.
    static func entryDates(
        now: Date,
        events: [WidgetEventSnapshot],
        horizon: TimeInterval,
        calendar: Calendar
    ) -> [Date] {
        let end = now.addingTimeInterval(horizon)
        var dates: Set<Date> = []
        var hourOffset = 0
        while let date = calendar.date(byAdding: .hour, value: hourOffset, to: now), date < end {
            dates.insert(date)
            hourOffset += 1
        }
        for event in events {
            let hourBeforeStart = event.startDate.addingTimeInterval(-3_600)
            for boundary in [hourBeforeStart, event.startDate, event.endDate] where boundary > now && boundary < end {
                dates.insert(boundary)
            }
        }
        return dates.sorted()
    }

    /// Pulls the current cache state from the shared app group and
    /// snapshots a `NextEventEntry` for the timeline.
    private func currentEntry(at date: Date) -> NextEventEntry {
        let allEvents = WidgetSharedStore.loadNextEvents()
        // Filter: only events still running from `date` (endDate > date).
        let relevant = allEvents
            .filter { $0.endDate > date }
            .sorted { $0.startDate < $1.startDate }
            .prefix(5)
        let isStale = self.isCacheStale(asOf: date)
        return NextEventEntry(
            date: date,
            upcomingEvents: Array(relevant),
            isStale: isStale
        )
    }

    /// Stale when the app never published or did not publish for 24 h.
    private func isCacheStale(asOf date: Date) -> Bool {
        guard let lastWrite = WidgetSharedStore.loadLastWriteAt() else { return true }
        return date.timeIntervalSince(lastWrite) > 24 * 3_600
    }
}
