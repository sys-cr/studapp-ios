//
//  Event.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Domain type for Stud.IP events / appointments.
//
//  Stud.IP events can be single- or multi-day, with/without location/description,
//  and depending on the institution with course binding (`courseId`) or as a
//  global institution-wide event (`courseId == nil`).
//
//  Security: `description` arrives in the JSON:API resource type as a string –
//  some Stud.IP modules store HTML there. `descriptionHtml` is therefore always
//  filtered through HtmlBodySanitizer (defense-in-depth, same rule as
//  Announcement.bodyHtml). `descriptionPlain` is the VoiceOver / list-snippet
//  fallback.
//

import Foundation

/// A Stud.IP event (appointment).
public struct Event: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id`. Unique within the institution.
    public let id: String

    /// Institution slug (tenant isolation).
    public let orgId: String

    /// Optional course reference. `nil` = global institution-wide event.
    public let courseId: String?

    /// Event title.
    public let title: String

    /// XSS-sanitized HTML of the description (may be empty).
    public let descriptionHtml: String

    /// Plain-text fallback of the description.
    public let descriptionPlain: String

    /// Location / room, if specified.
    public let location: String?

    /// Categories (e.g. "Lecture", "Tutorial", "Exam"). Stud.IP delivers
    /// them as a list – empty if not set.
    public let categories: [String]

    /// Start timestamp.
    public let start: Date

    /// End timestamp. For single-day events identical to `start` + duration.
    public let end: Date

    /// Creation timestamp (Stud.IP `mkdate`).
    public let mkdate: Date

    /// Last modification (Stud.IP `chdate`). Used for sorting + delta sync
    /// (`?filter[updated_since]=`).
    public let chdate: Date

    /// `true` if the session was cancelled in Stud.IP. Cancelled sessions
    /// stay in the list with a mark but never count as the next session
    /// and never get a reminder.
    public let isCancelled: Bool

    /// Creates an event.
    public init(
        id: String,
        orgId: String,
        courseId: String? = nil,
        title: String,
        descriptionHtml: String = "",
        descriptionPlain: String = "",
        location: String? = nil,
        categories: [String] = [],
        start: Date,
        end: Date,
        mkdate: Date,
        chdate: Date,
        isCancelled: Bool = false
    ) {
        self.id = id
        self.orgId = orgId
        self.courseId = courseId
        self.title = title
        self.descriptionHtml = descriptionHtml
        self.descriptionPlain = descriptionPlain
        self.location = location
        self.categories = categories
        self.start = start
        self.end = end
        self.mkdate = mkdate
        self.chdate = chdate
        self.isCancelled = isCancelled
    }

    // MARK: - Convenience

    /// Duration as `TimeInterval` (seconds). `0` if `end <= start` (invalid
    /// server data – the UI must tolerate this).
    public var duration: TimeInterval {
        max(0, self.end.timeIntervalSince(self.start))
    }

    /// `true` if the event is in the future (start after now).
    public var isUpcoming: Bool {
        self.start > Date()
    }

    /// `true` if the event is currently running (`start <= now <= end`).
    public var isOngoing: Bool {
        let now = Date()
        return self.start <= now && now <= self.end
    }

    /// `true` if `start` and `end` lie on different calendar days.
    /// Uses `Calendar.current` – deliberately local, not testable with another
    /// timezone; for tests use isMultiDay(in:).
    public var isMultiDay: Bool {
        isMultiDay(in: .current)
    }

    /// Variant with injectable calendar (for tests).
    public func isMultiDay(in calendar: Calendar) -> Bool {
        calendar.isDate(self.start, inSameDayAs: self.end) == false
    }
}

// MARK: - Next session

public extension Event {
    /// Splits upcoming events (sorted by start) into the next session that
    /// takes place and all others in their original order. Cancelled
    /// sessions never become the next one, but stay among the others so
    /// lists can show them with their mark.
    static func splitNextSession(_ events: [Event]) -> (next: Event?, others: [Event]) {
        guard let next = events.first(where: { $0.isCancelled == false }) else {
            return (nil, events)
        }
        return (next, events.filter { $0.id != next.id })
    }
}

// MARK: - Mapping from JSON:API

public extension Event {
    /// Builds an `Event` from the JSON:API resource type, sanitizing the HTML
    /// description **before** persistence.
    ///
    /// `courseId` precedence: explicit caller argument wins (for the
    /// course-detail path which calls `courses/{id}/events` and already
    /// knows the course), otherwise we fall back to the relationship
    /// embedded in the resource itself (for the `users/{id}/events`
    /// path which returns mixed-course events; without this fallback
    /// every event ends up `courseId == nil` and the events list loses
    /// its per-course color marker).
    static func from(
        resource: EventResource,
        orgId: String,
        courseId: String? = nil
    ) -> Event {
        let rawDescription = resource.description ?? ""
        let resolvedCourseId = courseId ?? resource.courseId
        return Event(
            id: resource.id,
            orgId: orgId,
            courseId: resolvedCourseId,
            title: resource.title,
            descriptionHtml: HtmlBodySanitizer.sanitize(rawDescription),
            descriptionPlain: HtmlBodySanitizer.plainText(rawDescription),
            location: resource.location,
            categories: resource.categories ?? [],
            start: resource.start,
            end: resource.end,
            mkdate: resource.mkdate,
            chdate: resource.chdate,
            isCancelled: resource.isCancelled
        )
    }
}
