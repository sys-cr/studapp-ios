//
//  SessionReminderPlan.swift
//  StudIpCore / Schedule
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Which sessions get a reminder, and when. Pure: the platform layer turns
//  the result into local notifications.
//
//  Rules: no reminder for a cancelled session or for one whose reminder
//  time has passed; only the next two weeks, because the system keeps at
//  most 64 pending notifications per app and the plan is renewed whenever
//  the app becomes active or the sessions are refreshed.
//

import Foundation

/// How long before a session its reminder fires.
public enum SessionReminderLeadTime: Int, CaseIterable, Sendable, Codable {
    case minutes10 = 10
    case minutes30 = 30
    case hour1 = 60

    /// The stored value, or 30 minutes for anything unknown.
    public init(storedMinutes: Int) {
        self = Self(rawValue: storedMinutes) ?? .minutes30
    }

    /// Lead time in seconds.
    public var interval: TimeInterval {
        TimeInterval(self.rawValue * 60)
    }
}

/// One planned reminder.
public struct SessionReminder: Hashable, Sendable {
    /// ID of the session the reminder belongs to.
    public let eventId: String
    /// When the reminder fires.
    public let fireDate: Date
    /// Start of the session.
    public let start: Date
    /// Session title without the Stud.IP type prefix.
    public let title: String
    /// Room, if known.
    public let location: String?
    /// The lead time the reminder was planned with.
    public let leadTime: SessionReminderLeadTime
}

/// Plans reminders for upcoming sessions.
public enum SessionReminderPlan {
    /// How far ahead reminders are planned.
    public static let horizon: TimeInterval = 14 * 24 * 3_600

    /// Upper bound, safely below the system's 64 pending notifications.
    public static let maxCount = 60

    /// The reminders for `events`, earliest first.
    public static func reminders(
        for events: [Event],
        now: Date,
        leadTime: SessionReminderLeadTime
    ) -> [SessionReminder] {
        let latestStart = now.addingTimeInterval(self.horizon)
        var seen = Set<String>()
        return events
            .filter { $0.isCancelled == false && $0.start <= latestStart }
            .map { self.reminder(for: $0, leadTime: leadTime) }
            .filter { $0.fireDate > now }
            .sorted { ($0.fireDate, $0.eventId) < ($1.fireDate, $1.eventId) }
            .filter { seen.insert($0.eventId).inserted }
            .prefix(self.maxCount)
            .map { $0 }
    }

    private static func reminder(for event: Event, leadTime: SessionReminderLeadTime) -> SessionReminder {
        let location = event.location?.trimmingCharacters(in: .whitespacesAndNewlines)
        return SessionReminder(
            eventId: event.id,
            fireDate: event.start.addingTimeInterval(-leadTime.interval),
            start: event.start,
            title: EventTitleCleaner.clean(event.title),
            location: location?.isEmpty == false ? location : nil,
            leadTime: leadTime
        )
    }
}
