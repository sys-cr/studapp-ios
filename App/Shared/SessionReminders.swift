//
//  SessionReminders.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Reminders before sessions: the stored choice and the one place that
//  renews the pending reminders from the local session cache. Called when
//  the app becomes active, after the sessions were refreshed and when the
//  choice changes; logout withdraws them.
//

import Foundation
import StudIpCore
import StudIpPlatform
import UserNotifications

enum SessionReminders {
    enum Key {
        static let enabled = "reminders.sessions.enabled"
        static let leadMinutes = "reminders.sessions.lead_minutes"
    }

    static let defaultLeadMinutes = SessionReminderLeadTime.minutes30.rawValue

    private static let scheduler = SessionReminderScheduler(
        center: UNUserNotificationCenter.current(),
        strings: SessionReminderStrings(body: Self.body(leadTime:location:))
    )

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: Key.enabled)
    }

    static var leadTime: SessionReminderLeadTime {
        let stored = UserDefaults.standard.object(forKey: Key.leadMinutes) as? Int
        return SessionReminderLeadTime(storedMinutes: stored ?? self.defaultLeadMinutes)
    }

    /// Renews the pending reminders for `orgId`, or withdraws them when
    /// reminders are off or notifications are not allowed.
    ///
    /// `epoch` is the session the caller started in: after a sign-out the
    /// previous account's sessions must not come back as reminders.
    static func refresh(
        orgId: String,
        repository: any EventRepository,
        epoch: SessionEpoch.Token,
        sessionEpoch: SessionEpoch = .shared,
        now: Date = Date()
    ) async {
        guard self.isEnabled, await self.isAllowed() else {
            return await self.scheduler.removeAll()
        }
        await self.registerCategory()
        let lead = self.leadTime
        let range = now ... now.addingTimeInterval(SessionReminderPlan.horizon + lead.interval)
        guard let events = try? await repository.inRange(range, orgId: orgId) else { return }
        guard sessionEpoch.isCurrent(epoch) else { return }
        await self.scheduler.replace(with: SessionReminderPlan.reminders(for: events, now: now, leadTime: lead))
        // A sign-out while the requests were being added has already
        // withdrawn the reminders; take back what this run added after it.
        if sessionEpoch.isCurrent(epoch) == false {
            await self.scheduler.removeAll()
        }
    }

    /// Withdraws every pending session reminder.
    static func clear() async {
        await self.scheduler.removeAll()
    }

    /// Withdraws everything planned for the account that signs out, at once.
    static func clearAtSignOut() {
        self.scheduler.withdrawEverything()
    }

    /// Registers the reminder category next to the app's other categories,
    /// so the lock screen shows only the placeholder while previews are hidden.
    private static func registerCategory() async {
        let center = UNUserNotificationCenter.current()
        let others = await center.notificationCategories()
            .filter { $0.identifier != SessionReminderScheduler.categoryIdentifier }
        let placeholder = String(localized: "feat.reminders.lock_screen_placeholder")
        center.setNotificationCategories(others.union([SessionReminderScheduler.category(placeholder: placeholder)]))
    }

    private static func isAllowed() async -> Bool {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    /// "Starts in 30 minutes · A310".
    private nonisolated static func body(leadTime: SessionReminderLeadTime, location: String?) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        let relative = formatter.localizedString(fromTimeInterval: leadTime.interval)
        let start = String(localized: "feat.reminders.body \(relative)")
        return location.map { start + " · " + $0 } ?? start
    }
}
