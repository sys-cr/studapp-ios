//
//  WidgetAppGroupWriter.swift
//  StudApp
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  App-side writer of the app-group state the widgets read: the upcoming
//  events, the access flag, and the wipe on logout and tenant purge.
//
//  The widget extension is a separate compilation unit, so the keys and the
//  snapshot shape are mirrored here rather than shared via import. They must
//  match `WidgetAppGroup` / `WidgetEventSnapshot` in the extension.
//

import Foundation
import StudIpCore
#if canImport(WidgetKit)
    import WidgetKit
#endif

/// Writes the widget-facing app-group state from the main app.
enum WidgetAppGroupWriter {
    /// The app group of this build (`STUDAPP_APP_GROUP` in Config/Signing.xcconfig).
    private static let suite = Bundle.main.object(forInfoDictionaryKey: "StudAppAppGroup") as? String
        ?? "group.de.studapp2.open"
    private static let nextEventsKey = "widget.next_events"
    private static let lastWriteAtKey = "widget.last_write_at"

    /// How far ahead the widget can look, and how many events it keeps.
    private static let horizon: TimeInterval = 7 * 24 * 3_600
    private static let maxEvents = 12

    /// Publishes the next events from the local cache. Only course title,
    /// times, room and the course's colour group leave the app sandbox – no
    /// lecturer names, no ids. Without `courseRepository` the colour stays
    /// empty and the widget draws its neutral dot.
    ///
    /// `epoch` is the session the caller's sync ran in. A sign-out since
    /// then has already cleared the widget; the previous account's events
    /// must not be written back.
    ///
    /// `syncedAt` is when the events were last confirmed by a successful
    /// server sync and becomes the widget's freshness stamp. `nil` (the
    /// sync failed or never succeeded) still publishes the cached events
    /// but keeps the previous stamp, so the widget's stale hint can appear.
    static func publishUpcomingEvents(
        orgId: String,
        repository: any EventRepository,
        courseRepository: (any CourseRepository)? = nil,
        syncedAt: Date?,
        epoch: SessionEpoch.Token,
        sessionEpoch: SessionEpoch = .shared,
        now: Date = Date()
    ) async {
        guard let defaults = UserDefaults(suiteName: suite) else { return }
        guard let events = try? await repository.inRange(now ... now.addingTimeInterval(Self.horizon), orgId: orgId)
        else { return }
        let courses = await (try? courseRepository?.all(forOrgId: orgId)) ?? []
        // Courses whose Stud.IP colour group is not known yet stay neutral.
        let colorGroups = Dictionary(
            courses.compactMap { course in course.colorGroup.map { (course.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        let snapshots = events
            .filter { $0.end > now && $0.isCancelled == false }
            .sorted { $0.start < $1.start }
            .prefix(Self.maxEvents)
            .map { event in
                Snapshot(
                    courseTitle: EventTitleCleaner.clean(event.title),
                    startDate: event.start,
                    endDate: event.end,
                    location: event.location,
                    colorGroup: event.courseId.flatMap { colorGroups[$0] }
                )
            }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(Array(snapshots)) else { return }
        // Checked after the cache read and right before the synchronous
        // write, so no suspension point lies in between.
        guard sessionEpoch.isCurrent(epoch) else { return }
        defaults.set(data, forKey: Self.nextEventsKey)
        if let syncedAt {
            defaults.set(syncedAt, forKey: Self.lastWriteAtKey)
        }
        Self.reloadTimelines()
    }

    /// Removes cached events, then reloads widget timelines. Best-effort – a missing app group is ignored so logout
    /// never blocks on it.
    static func clear() {
        guard let defaults = UserDefaults(suiteName: suite) else { return }
        defaults.removeObject(forKey: Self.nextEventsKey)
        defaults.removeObject(forKey: Self.lastWriteAtKey)
        Self.reloadTimelines()
    }

    /// Whether events are published – the tests' view of the app group.
    static var hasPublishedEvents: Bool {
        UserDefaults(suiteName: suite)?.data(forKey: nextEventsKey) != nil
    }

    /// The widget's freshness stamp – the tests' view of the app group.
    static var freshnessStamp: Date? {
        UserDefaults(suiteName: suite)?.object(forKey: lastWriteAtKey) as? Date
    }

    private static func reloadTimelines() {
        #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// Wire shape of `WidgetEventSnapshot` in the widget extension.
    private struct Snapshot: Encodable {
        let courseTitle: String
        let startDate: Date
        let endDate: Date
        let location: String?
        /// The course's colour marker; `nil` for events without a course.
        let colorGroup: Int?
    }
}
