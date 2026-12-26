//
//  SessionReminderScheduler.swift
//  StudIpPlatform / Reminders
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Turns a ``SessionReminderPlan`` into local notifications. Replacing is
//  idempotent: every reminder has a stable identifier per session, and
//  requests of sessions no longer in the plan are withdrawn. Other
//  notifications of the app stay untouched.
//
//  Unlocked, a reminder shows the course title, the lead time and the
//  room. With previews hidden on the lock screen – the iOS default – the
//  category's placeholder replaces title and text, so the lock screen
//  shows only that a session reminder arrived.
//

import Foundation
import OSLog
import StudIpCore
import UserNotifications

/// The part of `UNUserNotificationCenter` the scheduler needs.
public protocol PendingNotificationScheduling: AnyObject, Sendable {
    /// All requests waiting to fire.
    func pendingNotificationRequests() async -> [UNNotificationRequest]
    /// Withdraws waiting requests.
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    /// Withdraws everything that waits, without an answer.
    func removeAllPendingNotificationRequests()
    /// Adds a request, replacing one with the same identifier.
    func add(_ request: UNNotificationRequest) async throws
}

extension UNUserNotificationCenter: PendingNotificationScheduling {}

/// User-visible reminder texts, resolved by the app target.
public struct SessionReminderStrings: Sendable {
    /// Body from lead time and room, e.g. "In 30 min · A310".
    public let body: @Sendable (SessionReminderLeadTime, String?) -> String

    /// Creates the string set.
    public init(body: @Sendable @escaping (SessionReminderLeadTime, String?) -> String) {
        self.body = body
    }
}

/// Keeps the pending session reminders in step with a plan.
public actor SessionReminderScheduler {
    /// Prefix of every reminder identifier.
    public static let identifierPrefix = "session-reminder."

    /// Notification category of the reminders; the app registers it with
    /// the lock-screen placeholder (``category(placeholder:)``).
    public static let categoryIdentifier = "session-reminder"

    /// The reminders' category: no actions, and with previews hidden only
    /// `placeholder` instead of title and text.
    public static func category(placeholder: String) -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: self.categoryIdentifier,
            actions: [],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: placeholder,
            options: []
        )
    }

    private let center: any PendingNotificationScheduling
    private let strings: SessionReminderStrings
    private let logger = Logger(subsystem: "de.studapp2.open", category: "platform.reminders")
    /// The last queued operation. Each `replace` / `removeAll` waits for
    /// it before it starts, so their read-modify-write passes over the
    /// pending requests never interleave across suspension points.
    private var tail: Task<Void, Never>?

    /// Creates a scheduler posting to `center`.
    public init(center: any PendingNotificationScheduling, strings: SessionReminderStrings) {
        self.center = center
        self.strings = strings
    }

    /// Makes `reminders` the pending set of session reminders. Concurrent
    /// calls run one after another in call order; the last one wins.
    public func replace(with reminders: [SessionReminder]) async {
        await self.serialized { [self] in await self.performReplace(with: reminders) }
    }

    /// Withdraws every pending session reminder, after the operations
    /// queued before it.
    public func removeAll() async {
        await self.serialized { [self] in await self.performRemoveAll() }
    }

    /// Withdraws every notification still waiting, for the sign-out: all of
    /// them belong to the account that leaves. It neither asks the
    /// notification centre what is waiting nor waits for the queue, because
    /// the centre may never answer and a sign-out must not depend on it.
    public nonisolated func withdrawEverything() {
        self.center.removeAllPendingNotificationRequests()
    }

    /// Runs `operation` once every previously queued operation finished.
    private func serialized(_ operation: @escaping @Sendable () async -> Void) async {
        let previous = self.tail
        let task = Task {
            await previous?.value
            await operation()
        }
        self.tail = task
        await task.value
    }

    private func performReplace(with reminders: [SessionReminder]) async {
        let wanted = Set(reminders.map { Self.identifierPrefix + $0.eventId })
        let stale = await self.ownPendingIdentifiers().filter { wanted.contains($0) == false }
        if stale.isEmpty == false {
            self.center.removePendingNotificationRequests(withIdentifiers: stale)
        }
        for reminder in reminders {
            do {
                try await self.center.add(self.request(for: reminder))
            } catch {
                self.logger.error("Reminder not scheduled: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func performRemoveAll() async {
        let own = await self.ownPendingIdentifiers()
        guard own.isEmpty == false else { return }
        self.center.removePendingNotificationRequests(withIdentifiers: own)
    }

    private func ownPendingIdentifiers() async -> [String] {
        await self.center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.identifierPrefix) }
    }

    private func request(for reminder: SessionReminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = self.strings.body(reminder.leadTime, reminder.location)
        content.sound = .default
        content.threadIdentifier = "session-reminders"
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = ["type": "session-reminder"]
        // With its time zone the trigger is a moment, so a reminder stays
        // right when the device changes the zone before the app runs again.
        let components = Calendar.current.dateComponents(
            [.timeZone, .year, .month, .day, .hour, .minute, .second],
            from: reminder.fireDate
        )
        return UNNotificationRequest(
            identifier: Self.identifierPrefix + reminder.eventId,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        )
    }
}
